import importlib.util
import io
import unittest
from contextlib import ExitStack, redirect_stderr
from pathlib import Path
from unittest.mock import patch


SCRIPT = Path(__file__).resolve().parents[2] / "git/.config/dotfiles/tui.py"
spec = importlib.util.spec_from_file_location("dotfiles_tui", SCRIPT)
tui = importlib.util.module_from_spec(spec)
spec.loader.exec_module(tui)


class WorkingDirectoryTest(unittest.TestCase):
    def test_zed_working_directory(self):
        project = "work dir's files"
        for argument, env, expected in (
            (None, {"ZED_DIRNAME": project}, project),
            (None, {}, "."),
            (None, {"ZED_DIRNAME": ""}, "."),
            ("explicit directory", {"ZED_DIRNAME": project}, "explicit directory"),
        ):
            with self.subTest(argument=argument, env=env), ExitStack() as stack:
                argv = [str(SCRIPT), "zed", "yazi"]
                if argument is not None:
                    argv.append(argument)
                stack.enter_context(patch.object(tui.sys, "argv", argv))
                stack.enter_context(patch.dict(tui.os.environ, env, clear=True))
                stack.enter_context(
                    patch.object(tui, "executable", return_value="tool")
                )
                stack.enter_context(patch.object(tui, "launch_yazi"))
                stack.enter_context(patch.object(tui.signal, "signal"))
                chdir = stack.enter_context(patch.object(tui.os, "chdir"))
                tui.main()
                chdir.assert_called_once_with(Path(expected))

    def test_nvim_still_requires_a_working_directory(self):
        errors = io.StringIO()
        argv = [str(SCRIPT), "nvim", "yazi"]
        with patch.dict(tui.os.environ, {"ZED_DIRNAME": "work dir"}):
            with patch.object(tui.sys, "argv", argv), redirect_stderr(errors):
                with self.assertRaises(SystemExit) as result:
                    tui.main()
        self.assertEqual(result.exception.code, 2)
        self.assertRegex(errors.getvalue(), r"error: .*\bcwd\b")


if __name__ == "__main__":
    unittest.main()
