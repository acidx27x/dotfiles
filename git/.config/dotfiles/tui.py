#!/usr/bin/env python3
"""Launch terminal tools and return their selections to Neovim or Zed."""

import argparse
import json
import os
from pathlib import Path
import shutil
import signal
import subprocess
import sys
from tempfile import TemporaryDirectory


SCRIPT = str(Path(__file__).absolute())
WINDOWS = sys.platform == "win32"


def executable(*names):
    for name in names:
        path = shutil.which(name)
        if path:
            return os.path.abspath(path)
    raise SystemExit(f"tui: {' or '.join(names)} is required on PATH")


def open_files(editor, paths, line=0, wait=False):
    if not paths:
        return
    paths = [os.path.abspath(path) for path in paths]
    selection = editor.get("selection")
    if selection:
        files = [{"path": path} for path in paths]
        if line > 0:
            files[0]["line"] = line
        selection.write_text(json.dumps(files), encoding="utf-8")
        return

    command = [editor["executable"]]
    if editor["host"] == "zed":
        command.append("--existing")
        if wait:
            command.append("--wait")
        if line > 0:
            paths[0] = f"{paths[0]}:{line}"
        subprocess.run([*command, "--", *paths], check=True)
        return

    if wait:
        # Lazygit suspends for patch editing, with the terminal available to Neovim.
        if line > 0:
            command.append(f"+{line}")
        subprocess.run([*command, "--", *paths], check=True)
        return

    request = {
        "window": editor["window"],
        "files": [{"path": path} for path in paths],
    }
    if line > 0:
        request["files"][0]["line"] = line
    # Double apostrophes for the Vim string. JSON carries the file paths and lines.
    data = json.dumps(request).replace("'", "''")
    expr = f'''luaeval("require('core.tui').open(_A)", json_decode('{data}'))'''
    result = subprocess.run(
        [*command, "--server", editor["server"], "--remote-expr", expr],
        capture_output=True,
    )
    error = (result.stdout or result.stderr).decode("utf-8", errors="replace").strip()
    if result.returncode or error:
        raise SystemExit(f"tui: {error or 'Neovim handoff failed'}")


def broot_config():
    override = os.environ.get("BROOT_CONFIG_DIR")
    home = Path.home()
    if override:
        directory = Path(override).expanduser().absolute()
    elif WINDOWS:
        directory = Path(os.environ.get("APPDATA") or home / "AppData/Roaming")
        directory /= "dystroy/broot/config"
    elif sys.platform == "darwin":
        directory = home / ".config/broot"
        legacy = home / "Library/Application Support/org.dystroy.broot"
        if not directory.exists() and legacy.is_dir():
            directory = legacy
    else:
        xdg = Path(os.environ.get("XDG_CONFIG_HOME", ""))
        directory = (xdg if xdg.is_absolute() else home / ".config") / "broot"

    for name in ("conf.hjson", "conf.toml"):
        path = directory / name
        if path.is_file():
            return path
    return None


def launch_broot(tool, editor, temp):
    config = temp / "broot.toml"
    selection = temp / "broot.json"
    installed = broot_config()
    # Broot tries verbs in read order and reads a file's imports after its own verbs.
    options = "quit_on_last_cancel = true\n" if editor["host"] == "nvim" else ""
    if installed:
        options += f"imports = {json.dumps([str(installed)], ensure_ascii=False)}\n"
    command = [sys.executable, SCRIPT, "_select", str(selection), "{line}", "{file}"]
    config.write_text(
        options
        + '[[verbs]]\ninvocation = "open-in-editor"\nkey = "enter"\napply_to = "file"\n'
        + f"external = {json.dumps(command, ensure_ascii=False)}\nleave_broot = true\n",
        encoding="utf-8",
    )
    subprocess.run(
        [tool, "--conf", config, "--cmd", ":mode_input"],
        env=dict(os.environ, BR_INSTALL="no"),
        check=True,
    )
    if selection.is_file():
        line, path = json.loads(selection.read_text(encoding="utf-8"))
        open_files(editor, [path], line)


def launch_yazi(tool, editor, temp):
    selection = temp / "yazi-paths"
    # Yazi can read the launching shell's PWD even after the launcher changes cwd.
    subprocess.run([tool, "--chooser-file", selection, Path.cwd()], check=True)
    if selection.is_file():
        entries = selection.read_bytes().split(b"\n")
        paths = [os.fsdecode(path) for path in entries if path]
        open_files(editor, [path for path in paths if not Path(path).is_dir()])


def launch_lazygit(tool, editor, temp):
    root = subprocess.run(
        [executable("git"), "rev-parse", "--show-toplevel"], capture_output=True
    )
    if root.returncode:
        raise SystemExit(f"tui: Lazygit needs a Git worktree ({Path.cwd()})")
    os.chdir(os.fsdecode(root.stdout.rstrip(b"\r\n")))

    env = os.environ.copy()
    config_files = env.get("LG_CONFIG_FILE")
    if not config_files:
        config_dir = subprocess.check_output([tool, "--print-config-dir"])
        config = Path(os.fsdecode(config_dir.rstrip(b"\r\n"))) / "config.yml"
        config_files = str(config) if config.is_file() else ""

    # Lazygit uses the platform shell and quotes the filenames in its templates.
    env.update(
        DOTFILES_TUI_PYTHON=sys.executable,
        DOTFILES_TUI_SCRIPT=SCRIPT,
        DOTFILES_TUI_EDITOR=json.dumps(editor),
    )
    if WINDOWS:
        command = '"%DOTFILES_TUI_PYTHON%" "%DOTFILES_TUI_SCRIPT%" _edit'
    else:
        command = '"$DOTFILES_TUI_PYTHON" "$DOTFILES_TUI_SCRIPT" _edit'
    overlay = temp / "lazygit.yml"
    settings = {
        "edit": f"{command} open 0 {{{{filename}}}}",
        "editAtLine": f"{command} open {{{{line}}}} {{{{filename}}}}",
        "editAtLineAndWait": f"{command} wait {{{{line}}}} {{{{filename}}}}",
        "editInTerminal": False,
    }
    # JSON is valid YAML.
    overlay.write_text(json.dumps({"os": settings}), encoding="utf-8")
    layers = [config_files, str(overlay)] if config_files else [str(overlay)]
    env["LG_CONFIG_FILE"] = ",".join(layers)
    subprocess.run([tool], env=env, check=True)


def main():
    if sys.argv[1:2] == ["_select"]:
        _, _, selection, line, path = sys.argv
        Path(selection).write_text(json.dumps([int(line), path]), encoding="utf-8")
        return
    if sys.argv[1:2] == ["_edit"]:
        _, _, mode, line, *paths = sys.argv
        editor = json.loads(os.environ["DOTFILES_TUI_EDITOR"])
        open_files(editor, paths, int(line), wait=mode == "wait")
        return

    launchers = {"broot": launch_broot, "yazi": launch_yazi, "lazygit": launch_lazygit}
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("host", choices=("nvim", "zed"))
    parser.add_argument("tool", choices=launchers)
    parser.add_argument(
        "cwd", type=Path, nargs="?", help="working directory (required for Neovim)"
    )
    parser.add_argument("--server")
    parser.add_argument("--window", type=int)
    parser.add_argument("--nvim")
    parser.add_argument("--selection-file", type=Path)
    args = parser.parse_args()
    if args.cwd is None:
        if args.host == "nvim":
            parser.error("Neovim requires a working directory (cwd)")
        args.cwd = Path(os.environ.get("ZED_DIRNAME") or ".")

    tool = executable(args.tool)
    if args.host == "nvim" and args.selection_file and args.tool != "lazygit":
        editor = {"host": "nvim", "selection": args.selection_file.absolute()}
    elif args.host == "nvim":
        if not (args.server and args.window and args.nvim):
            parser.error("Neovim requires --server, --window and --nvim")
        editor = dict(
            host="nvim", executable=args.nvim, server=args.server, window=args.window
        )
    else:
        editor = dict(host="zed", executable=executable("zed", "zeditor"))

    os.chdir(args.cwd)
    if not WINDOWS:
        for sig in (signal.SIGHUP, signal.SIGTERM):
            signal.signal(sig, exit_on_signal)
    with TemporaryDirectory(prefix="dotfiles-tui-") as temp:
        launchers[args.tool](tool, editor, Path(temp))


def exit_on_signal(signum, _frame):
    raise SystemExit(128 + signum)


if __name__ == "__main__":
    try:
        main()
    except (OSError, subprocess.CalledProcessError) as error:
        raise SystemExit(f"tui: {error}") from None
    except KeyboardInterrupt:
        raise SystemExit(130) from None
