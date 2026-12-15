# VS Code Remote SSH

## Recover a failed remote server download

On your local VS Code client, run:

```sh
code --version
```

Copy the full commit hash from the second line (or Help → About → Commit). Run the installer
from the repository root on the remote Linux host or inside WSL, as the user VS Code connects as.
Replace the example commit with your client's commit.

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

The installer only downloads the server files. On CentOS 7, configure the Homebrew runtime
separately using Microsoft's
[legacy Linux workaround][legacy].
Export `VSCODE_SERVER_CUSTOM_GLIBC_LINKER`, `VSCODE_SERVER_CUSTOM_GLIBC_PATH` and
`VSCODE_SERVER_PATCHELF_PATH` before the non-interactive return in `~/.bashrc` so Remote SSH
can see them. Do not globally set
`LD_LIBRARY_PATH`. The installer does not replace system libraries, patch executables, or install
extensions.

If the remote host cannot reach Microsoft's download service, set `remote.SSH.localServerDownload`
to `"always"` on the local client so Remote SSH can download and transfer the server over SSH. See
the [Remote SSH guide](https://code.visualstudio.com/docs/remote/ssh).

## Verify changes

Run the installer tests with stub downloads and a disposable home:

```bash
bash setup/tests/vscode-server.Tests.sh
```

[legacy]: https://code.visualstudio.com/docs/remote/faq#_can-i-run-vs-code-server-on-older-linux-distributions
