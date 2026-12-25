import importlib.util
import os
import stat
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch


SCRIPT = Path(__file__).resolve().parents[1] / "zed-settings.py"


class ZedSettingsTest(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        root = Path(self.directory.name)
        spec = importlib.util.spec_from_file_location("zed_settings", SCRIPT)
        self.settings = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(self.settings)
        self.settings.SHARED = root / "settings.shared.json"
        self.settings.ACTIVE = root / "settings.json"
        self.settings.SHARED.write_text('{\n  "read_ssh_config": true\n}\n')

    def test_sync_preserves_local_settings_after_shared_update(self):
        self.settings.sync()
        active = self.settings.ACTIVE
        active.write_text(
            active.read_text()
            .replace(
                '"ssh_connections": [],',
                '"ssh_connections": [{"host": "machine-a"}],',
            )
            .replace(
                '"proxy": "",',
                '"proxy": "http://localhost:8080",',
            )
            .replace(
                '"agent_servers": {}',
                '"agent_servers": {"my-agent": {"default_config_options": '
                '{"model": "local-model", "reasoning_effort": "high"}}}',
            )
        )
        self.settings.SHARED.write_text('{\n  "read_ssh_config": false\n}\n')

        self.settings.sync()

        self.assertIn("machine-a", active.read_text())
        self.assertIn('"proxy": "http://localhost:8080"', active.read_text())
        self.assertIn('"model": "local-model"', active.read_text())
        self.assertIn('"reasoning_effort": "high"', active.read_text())
        self.assertIn('"read_ssh_config": false', active.read_text())

    def test_sync_adds_acp_settings_to_existing_local_section(self):
        self.settings.SHARED.write_text("{\n}\n")
        self.settings.sync()
        active = self.settings.ACTIVE
        local = '  "fixture": {\n    "agent_servers": {"nested": {}}\n  } // keep\n'
        active.write_text(self.settings.render(local, ""))

        self.settings.sync()

        self.assertEqual(
            self.settings.read_active()["local"], '  "agent_servers": {},\n' + local
        )
        self.assertNotIn('"agent_servers"', self.settings.read_active()["shared"])

    def test_sync_keeps_inline_acp_settings_over_repeated_runs(self):
        self.settings.sync()
        active = self.settings.ACTIVE
        inline = (
            '  "proxy": "", '
            r'"agent_\u0073ervers" /* keep this comment */: {"my-agent": {}},'
            "\n"
        )
        active.write_text(
            active.read_text().replace(
                '  "proxy": "",\n  "agent_servers": {},\n', inline
            )
        )
        self.settings.SHARED.write_text('{\n  "read_ssh_config": false\n}\n')

        self.settings.sync()
        after = active.read_bytes()
        self.settings.sync()

        self.assertIn(inline, self.settings.read_active()["local"])
        self.assertNotIn('"agent_servers": {}', active.read_text())
        self.assertEqual(active.read_bytes(), after)

    def test_first_shared_member_gets_a_separator_before_local_comments(self):
        active, shared = self.settings.ACTIVE, self.settings.SHARED
        member = '  "agent_servers": {}'
        comment = ' /* keep { and , } */ // keep this too\n'
        shared_member = '  // Shared comment\n  "read_ssh_config": true\n'
        for action, old_shared in (
            (self.settings.sync, ""),
            (self.settings.promote, '  /* old shared comment */\n'),
        ):
            with self.subTest(action=action.__name__):
                initial = self.settings.render(member + comment, old_shared)
                active.write_text(initial)
                self.assertEqual(self.settings.read_active()["local"], member + comment)
                if action == self.settings.sync:
                    shared.write_text("{\n" + shared_member + "}\n")
                else:
                    shared.write_text("{\n" + old_shared + "}\n")
                    active.write_text(initial.replace(old_shared, shared_member))

                action()

                match = self.settings.read_active()
                self.assertEqual(match["local"], member + "," + comment)
                self.assertEqual(match["shared"], shared_member)
                self.assertEqual(match["hash"], self.settings.digest(shared_member))
                self.assertEqual(shared.read_text(), "{\n" + shared_member + "}\n")
                after = active.read_bytes()
                self.settings.sync()
                self.assertEqual(active.read_bytes(), after)

    def test_promote_shared_edit_without_connections(self):
        self.settings.sync()
        active = self.settings.ACTIVE
        active.write_text(
            active.read_text()
            .replace('"ssh_connections": [],', '"ssh_connections": [{"host": "local"}],')
            .replace('"agent_servers": {}', '"agent_servers": {"my-agent": {}}')
            .replace('"read_ssh_config": true', '"read_ssh_config": false')
        )

        with self.assertRaisesRegex(ValueError, "promote"):
            self.settings.sync()
        self.settings.promote()

        self.assertIn('"read_ssh_config": false', self.settings.SHARED.read_text())
        self.assertNotIn("local", self.settings.SHARED.read_text())
        self.assertNotIn('"agent_servers"', self.settings.SHARED.read_text())
        self.assertIn('"my-agent"', active.read_text())
        self.assertIn("local", active.read_text())

    def test_partial_write_preserves_settings(self):
        active = self.settings.ACTIVE
        shared = self.settings.SHARED
        write_text = Path.write_text

        def partial_write(path, content, *args, **kwargs):
            write_text(path, content[:16], *args, **kwargs)
            raise OSError("simulated partial write")

        for action in (self.settings.sync, self.settings.promote):
            with self.subTest(action=action.__name__):
                active.unlink(missing_ok=True)
                shared.write_text('{\n  "read_ssh_config": true\n}\n')
                self.settings.sync()
                active.write_text(
                    active.read_text().replace('"proxy": ""', '"proxy": "local"')
                )
                edited = '{\n  "read_ssh_config": false\n}\n'
                if action == self.settings.sync:
                    shared.write_text(edited)
                else:
                    active.write_text(
                        active.read_text().replace(
                            '"read_ssh_config": true', '"read_ssh_config": false'
                        )
                    )
                before = {path: path.read_bytes() for path in (active, shared)}

                with patch.object(
                    Path, "write_text", autospec=True, side_effect=partial_write
                ):
                    with self.assertRaisesRegex(OSError, "simulated partial write"):
                        action()

                self.assertEqual({path: path.read_bytes() for path in before}, before)
                self.assertEqual(set(active.parent.iterdir()), {active, shared})
                action()
                self.assertIn('"proxy": "local"', active.read_text())
                self.assertEqual(shared.read_text(), edited)

    def test_sync_preserves_symlink_and_target_permissions(self):
        self.settings.sync()
        target = self.settings.ACTIVE
        link = target.with_name("deployed.json")
        try:
            link.symlink_to(target.name)
        except OSError as error:
            if getattr(error, "winerror", None) == 1314:
                self.skipTest("Windows symlink privileges are required")
            raise
        if os.name != "nt":
            target.chmod(0o640)
        self.settings.ACTIVE = link
        self.settings.SHARED.write_text('{\n  "read_ssh_config": false\n}\n')

        self.settings.sync()

        self.assertEqual(link.readlink(), Path(target.name))
        self.assertIn('"read_ssh_config": false', target.read_text())
        if os.name != "nt":
            self.assertEqual(stat.S_IMODE(target.stat().st_mode), 0o640)

    def test_promote_retry_after_shared_write_preserves_local_settings(self):
        self.settings.sync()
        active = self.settings.ACTIVE
        shared = self.settings.SHARED
        edited = (
            active.read_text()
            .replace('"ssh_connections": [],', '"ssh_connections": [{"host": "local"}],')
            .replace('"agent_servers": {}', '"agent_servers": {"my-agent": {}}')
            .replace('"read_ssh_config": true', '"read_ssh_config": false')
        )
        active.write_text(edited)
        replace = Path.replace

        def interrupt_active_replace(path, target):
            if target == active.resolve():
                raise KeyboardInterrupt
            return replace(path, target)

        with patch.object(
            Path, "replace", autospec=True, side_effect=interrupt_active_replace
        ):
            with self.assertRaises(KeyboardInterrupt):
                self.settings.promote()

        promoted = '{\n  "read_ssh_config": false\n}\n'
        self.assertEqual(shared.read_text(), promoted)
        self.assertEqual(active.read_text(), edited)
        local = self.settings.read_active()["local"]
        self.settings.promote()

        match = self.settings.read_active()
        self.assertEqual(shared.read_text(), promoted)
        self.assertEqual(match["local"], local)
        self.assertEqual(match["shared"], self.settings.body(promoted))
        self.assertEqual(match["hash"], self.settings.digest(match["shared"]))
        self.settings.sync()

    def test_promote_refuses_newer_shared_source(self):
        self.settings.sync()
        active = self.settings.ACTIVE
        shared = self.settings.SHARED
        edited = active.read_text().replace('"read_ssh_config": true', '"read_ssh_config": false')
        active.write_text(edited)
        newer = '{\n  "read_ssh_config": true,\n  "tab_size": 4\n}\n'
        shared.write_text(newer)

        with self.assertRaisesRegex(ValueError, "merge"):
            self.settings.promote()

        self.assertEqual(active.read_text(), edited)
        self.assertEqual(shared.read_text(), newer)

    def test_promote_refuses_local_settings_in_shared_section(self):
        for setting in (
            '"ssh_connections": []',
            '"wsl_connections": []',
            '"proxy": ""',
            '"agent_servers": {}',
            '"tab_size": 3, "proxy": "local"',
            '"ssh_connections" /* machine-local */ : []',
            '"wsl_connections" // machine-local\n  : []',
            r'"agent_\u0073ervers": {}',
        ):
            with self.subTest(setting=setting):
                self.settings.ACTIVE.unlink(missing_ok=True)
                self.settings.sync()
                active = self.settings.ACTIVE
                active.write_text(
                    active.read_text().replace(
                        '"read_ssh_config": true',
                        setting + ',\n  "read_ssh_config": true',
                    )
                )
                before = active.read_bytes(), self.settings.SHARED.read_bytes()

                with self.assertRaisesRegex(ValueError, "LOCAL section"):
                    self.settings.promote()

                self.assertEqual(
                    (active.read_bytes(), self.settings.SHARED.read_bytes()), before
                )

    def test_promote_refuses_matching_unsafe_shared_source(self):
        self.settings.sync()
        active, shared = self.settings.ACTIVE, self.settings.SHARED
        active.write_text(
            active.read_text().replace(
                '"read_ssh_config": true', '"read_ssh_config": true, "proxy": "local"'
            )
        )
        shared.write_text('{\n' + self.settings.read_active()["shared"] + '}\n')
        before = active.read_bytes(), shared.read_bytes()

        with self.assertRaisesRegex(ValueError, "LOCAL section"):
            self.settings.promote()

        self.assertEqual((active.read_bytes(), shared.read_bytes()), before)

    def test_promote_preserves_nested_keys_and_jsonc_text(self):
        self.settings.sync()
        active, shared = self.settings.ACTIVE, self.settings.SHARED
        content = (
            '  // "proxy": "commented",\n'
            '  /* A block comment with braces {[]} and a key:\n'
            '    "agent_servers": {},\n'
            '  */\n'
            '  "nested": [{\n'
            '    "wsl_connections": [],\n'
            '    "ssh_connections": [],\n'
            '  }],\n'
            r'  "example": "the text \"proxy\": \"local\" //[{}]"' "\n"
        )
        active.write_text(
            active.read_text().replace('  "read_ssh_config": true\n', content)
        )

        self.settings.promote()
        self.settings.sync()

        self.assertEqual(shared.read_text(), '{\n' + content + '}\n')
        self.assertEqual(self.settings.read_active()["shared"], content)

    def test_sync_refuses_proxy_and_acp_in_shared_source(self):
        self.settings.sync()
        active = self.settings.ACTIVE
        before = active.read_bytes()
        for setting in (
            '"proxy": "http://localhost:8080"',
            '"agent_servers": {}',
            '"tab_size": 3, "proxy": "local"',
            r'"agent_\u0073ervers" /* machine-local */: {}',
        ):
            with self.subTest(setting=setting):
                self.settings.SHARED.write_text('{\n  ' + setting + '\n}\n')

                with self.assertRaisesRegex(ValueError, "LOCAL section"):
                    self.settings.sync()

                self.assertEqual(active.read_bytes(), before)

    def test_sync_refuses_unmarked_active_file(self):
        self.settings.ACTIVE.write_text('{"ssh_connections": []}\n')

        with self.assertRaisesRegex(ValueError, "no recognized sections"):
            self.settings.sync()


if __name__ == "__main__":
    unittest.main()
