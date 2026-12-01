---
name: dotfiles-python-setup
description: >-
  Edit or review this repository's Python setup helpers and tests. Use for the Zed settings
  CLI, generated files, deployment links, and recovery after an interrupted write.
---

# Dotfiles Python setup

- Keep the documented `python3` and `python` setup commands runnable with the standard library.
  Reuse `argparse` for the CLI and `pathlib` for filesystem paths. Keep imports free of writes and
  read and write settings with explicit UTF-8. See
  [CLI Creator](https://github.com/openai/skills/blob/main/skills/.curated/cli-creator/SKILL.md).
- Before changing a write path, trace it from the script into the deployment described in
  [Zed settings](../../../zed.md). A replacement at a symlink path replaces the link itself. If a
  change uses atomic replacement, identify the intended target first and stage the temporary file
  beside it. Check the link and target in a disposable fixture. See
  [Python filesystem operations](https://docs.python.org/3/library/os.html#os.replace).
- For Zed changes, preserve the machine-local section and keep it separate from tracked shared
  settings. Preserve the digest that links the generated shared section to its source. Exercise
  `sync`, `promote`, a conflicting shared edit, and retry after interruption between the two writes.
  Check both file contents and the refreshed digest. Keep JSONC comments and section markers intact
  when changing the format.
- From the repository root, run `python3 setup/tests/zed_settings_test.py` on Unix or
  `python setup/tests/zed_settings_test.py` on Windows. Reuse the suite's `unittest` and
  `TemporaryDirectory` fixtures for file changes. For CLI changes, also exercise the script's
  `--help` and affected commands against a disposable checkout fixture. See
  [Python Cookbook](https://github.com/stas00/python-cookbook/blob/master/SKILL.md).
