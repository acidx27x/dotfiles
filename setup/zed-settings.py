#!/usr/bin/env python3
"""Keep Zed's machine-local connections, proxy, and ACP settings separate."""

import argparse
import hashlib
import json
import os
import re
import stat
import tempfile
from pathlib import Path


CONFIG_DIR = Path(__file__).resolve().parent.parent / "zed" / ".config" / "zed"
SHARED = CONFIG_DIR / "settings.shared.json"
ACTIVE = CONFIG_DIR / "settings.json"
LOCAL_START = "  // BEGIN LOCAL SETTINGS (this machine only)\n"
LOCAL_END = "  // END LOCAL SETTINGS\n"
SHARED_END = "  // END SHARED SETTINGS\n"
ACTIVE_PATTERN = re.compile(
    r"\A\{\n"
    + re.escape(LOCAL_START)
    + r"(?P<local>.*?)"
    + re.escape(LOCAL_END)
    + r"  // BEGIN SHARED SETTINGS sha256=(?P<hash>[0-9a-f]{64})\n"
    + r"(?P<shared>.*?)"
    + re.escape(SHARED_END)
    + r"\}\n\Z",
    re.DOTALL,
)
DEFAULT_LOCAL = (
    '  "wsl_connections": [],\n'
    '  "ssh_connections": [],\n'
    '  "proxy": "",\n'
    '  "agent_servers": {},\n'
)
LOCAL_SETTINGS = {"ssh_connections", "wsl_connections", "proxy", "agent_servers"}
JSONC_TOKEN = re.compile(r'//[^\r\n]*|/\*.*?\*/|"(?:[^"\\]|\\.)*"|\S', re.DOTALL)


def jsonc_tokens(section: str):
    for match in JSONC_TOKEN.finditer(section):
        if not match[0].startswith(("//", "/*")):
            yield match


def top_level_keys(section: str):
    # Each section is an object body without its outer braces.
    depth = 0
    candidate = None
    for match in jsonc_tokens(section):
        token = match[0]
        if token in ("{", "["):
            depth += 1
        elif token in ("}", "]"):
            depth -= 1
        elif depth == 0 and token == ":" and candidate is not None:
            yield json.loads(candidate)
        candidate = token if depth == 0 and token.startswith('"') else None


def body(content: str) -> str:
    if not content.startswith("{\n") or not content.endswith("}\n"):
        raise ValueError("Shared settings must start with '{' and end with '}' on their own lines")
    result = content[2:-2]
    if not LOCAL_SETTINGS.isdisjoint(top_level_keys(result)):
        raise ValueError(
            "Move SSH/WSL connections, proxy, and agent_servers to the LOCAL section"
        )
    return result


def digest(content: str) -> str:
    return hashlib.sha256(content.encode("utf-8")).hexdigest()


def read_active():
    match = ACTIVE_PATTERN.fullmatch(ACTIVE.read_text(encoding="utf-8"))
    if match is None:
        raise ValueError(
            f"{ACTIVE} has no recognized sections; move its changes into the shared "
            "or local section first"
        )
    return match


def render(local: str, shared: str) -> str:
    if next(jsonc_tokens(shared), None) is not None:
        # A local-only object can omit its last comma until shared settings are added.
        last = None
        for token in jsonc_tokens(local):
            last = token
        if last is not None and last[0] != ",":
            end = last.end()
            local = local[:end] + "," + local[end:]
    return (
        "{\n"
        + LOCAL_START
        + local
        + LOCAL_END
        + f"  // BEGIN SHARED SETTINGS sha256={digest(shared)}\n"
        + shared
        + SHARED_END
        + "}\n"
    )


def replace_settings(path: Path, content: str) -> None:
    # Replace the target file so deployment links continue to point to it.
    target = path.resolve()
    fd, filename = tempfile.mkstemp(prefix=f".{target.name}.", dir=target.parent)
    staged = Path(filename)
    try:
        os.close(fd)
        staged.write_text(content, encoding="utf-8")
        if target.exists():
            staged.chmod(stat.S_IMODE(target.stat().st_mode))
        staged.replace(target)
    finally:
        staged.unlink(missing_ok=True)


def sync():
    shared = body(SHARED.read_text(encoding="utf-8"))
    local = DEFAULT_LOCAL
    if ACTIVE.exists():
        match = read_active()
        if digest(match["shared"]) != match["hash"]:
            raise ValueError("Zed changed the shared section; run 'promote' before 'sync'")
        local = match["local"]
    if "agent_servers" not in top_level_keys(local):
        # The last existing property may have no trailing comma.
        local = '  "agent_servers": {},\n' + local
    content = render(local, shared)
    if not ACTIVE.exists() or ACTIVE.read_text(encoding="utf-8") != content:
        replace_settings(ACTIVE, content)
        print(f"Updated {ACTIVE}")
    else:
        print("Zed settings are already in sync")


def promote():
    match = read_active()
    source = body(SHARED.read_text(encoding="utf-8"))
    shared = match["shared"]
    # A previous promotion may have written the shared file before updating the marker.
    if source != shared:
        if digest(source) != match["hash"]:
            raise ValueError(
                "Shared settings changed since the last sync; "
                "merge the two shared sections manually"
            )
        content = "{\n" + shared + "}\n"
        body(content)
        replace_settings(SHARED, content)
    replace_settings(ACTIVE, render(match["local"], shared))
    print(f"Promoted shared settings to {SHARED}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("sync", "promote"))
    args = parser.parse_args()
    try:
        if args.action == "sync":
            sync()
        else:
            promote()
    except (OSError, ValueError) as error:
        parser.exit(1, f"Error: {error}\n")


if __name__ == "__main__":
    main()
