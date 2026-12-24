# VS Code

For the optional runtime workaround and C/C++ setup on older x86-64 Linux hosts, see the
[shared Homebrew guide](setup/homebrew-shared/old-linux.md#vs-code-remote-ssh).

## Recover a failed remote server download

On your local VS Code client, run:

```sh
code --version
```

Copy the full commit hash from the second line (or Help → About → Commit). Run the installer from
the repository root on the remote Linux host or inside WSL, as the user VS Code connects as. Replace
the example commit with your client's commit.

```bash
./setup/vscode-server.sh 0123456789abcdef0123456789abcdef01234567
```

The installer uses `curl` and `tar` to download the matching stable CLI and server payloads from
Microsoft for x86_64 or ARM64. It targets the current Remote SSH exec server layout:

- `~/.vscode-server/code-COMMIT`
- `~/.vscode-server/cli/servers/Stable-COMMIT/server/`

For a custom server installation path, set `VSCODE_AGENT_FOLDER` to the same directory used by
Remote SSH. Existing complete payloads are kept; move an incomplete installation aside before
retrying. Reconnect from VS Code once installation finishes.

This command only downloads files. If the same commit downloads repeatedly, check the startup errors
in **Remote-SSH: Show Log**.

If the remote host cannot reach Microsoft's download service, set `remote.SSH.localServerDownload`
to `"always"` on the local client so Remote SSH can download and transfer the server over SSH. See
the [Remote SSH guide](https://code.visualstudio.com/docs/remote/ssh).

## Install an extension

Run [vscode-extension.sh](setup/vscode-extension.sh) in Bash with `code`, `curl`, `jq` and `unzip`
on PATH. Use a local terminal for a local installation. For Remote SSH, run it in the connected
window's integrated terminal, where `command -v code` points to `bin/remote-cli/code`.

Pass one argument. Use the full Marketplace ID for the latest compatible stable version, append
`@MAJOR.MINOR.PATCH` for an exact release, or supply an HTTPS URL for a specific VSIX.

```bash
./setup/vscode-extension.sh redhat.vscode-yaml
./setup/vscode-extension.sh redhat.vscode-yaml@1.15.0
release=https://github.com/redhat-developer/vscode-yaml/releases/download/1.15.0
./setup/vscode-extension.sh "$release/vscode-yaml-1.15.0-1.vsix"
```

For Marketplace IDs, the script selects a build for the current OS and VS Code architecture or a
universal package whose engine requirement matches the version reported by `code --version`.
A direct URL bypasses Marketplace. Choose the VSIX for the host where the extension will run.
An explicit version or URL permits a downgrade, but not an incompatible installation.

The script downloads to a temporary directory, checks the extension ID, version and
`engines.vscode` requirement from the VSIX and installs the file with `code --install-extension`.
It skips an installed match, verifies the result with `code --list-extensions --show-versions`
and removes the temporary files on exit.
[VS Code CLI](https://code.visualstudio.com/docs/configure/command-line)

## Verify changes

The offline extension test also uses `zip` to build sample packages.

```bash
bash setup/tests/vscode-server.Tests.sh
bash setup/tests/vscode-extension.Tests.sh
```
