# Shared toolchain on older Linux distributions

Use this guide on glibc-based Linux hosts where the system tools or libraries are too old for the
software you need. The shared Homebrew provisioner accepts `x86_64` and `aarch64`. The optional
[VS Code Remote SSH workaround](#vs-code-remote-ssh) requires `x86_64`.

Record the target's architecture, kernel, glibc version and distribution before choosing bootstrap
tools.

```sh
uname -rm
getconf GNU_LIBC_VERSION
if [ -r /etc/os-release ]; then cat /etc/os-release; fi
```

Run the checks on a disposable VM matching the target's distribution, architecture and kernel. Take
a snapshot first. A container shares its host's kernel. Homebrew can supply newer libraries, but
each formula still needs to run on the target kernel.
[Homebrew Linux support tiers](https://docs.brew.sh/Support-Tiers)

## Bootstrap

1. Use trusted repositories for the installed distribution and update the host's CA trust. Install
   GCC and G++ with development headers, Git, curl, Perl, sudo, make, binutils, ACL tools, and
   standard build utilities. Check that `getent` and `flock` are available. Provisioning needs
   `/usr/bin/gcc` and `/usr/bin/g++` even if projects will use Brew's GCC.
2. Run `./setup/homebrew-shared/manage.sh plan` from the repository root. If Git or curl is too old,
   supply a compatible build in `/opt/bootstrap/bin`. Choose builds for the target architecture,
   glibc and kernel. Include their runtime dependencies, Git HTTPS helper, and a working trust
   store. Keep the bootstrap tree under administrator control and verify its packages against their
   published checksums. The provisioning preflight runs the compiler and tests curl/TLS and Git
   HTTPS in the Brew owner's effective environment. During bootstrap, the provisioner passes the
   selected Git and curl paths to Homebrew for Bundle.
3. Use `plan`, `apply`, and `check` from the [admin guide](README.md). Record the bootstrap tool
   versions and the package versions reported by the checks.
4. After the first successful publication, move the bootstrap directory aside on the disposable
   guest if you supplied one. Repeat `apply` and `check`. In an ordinary developer shell, source
   `/home/linuxbrew/.linuxbrew/etc/homebrew-shared/env.sh` and run
   `homebrew-shared-tool-path-prepend git curl`. Verify that `command -v git curl` shows the
   respective `opt/git/bin` and `opt/curl/bin` paths. Record `git --version` and `curl --version`.

## Build and debug a threaded program

Copy [threads.c](tests/threads.c) to a developer-owned working directory. Run these commands from
there as an ordinary user. Build the system baseline before selecting the shared assembler and
linker. The GCC profile chooses the installed versioned driver pair.

```sh
. /home/linuxbrew/.linuxbrew/etc/homebrew-shared/env.sh
homebrew-shared-path-remove
/usr/bin/gcc -g -O0 -pthread threads.c -o thread-system

homebrew-shared-tool-path-prepend gdb
homebrew-shared-toolchain gcc
command -v "$CC" "$CXX" as ld gdb
"$CC" -g -O0 -pthread threads.c -o thread-brew
"$CXX" -x c++ -g -O0 -pthread threads.c -o thread-brew-cxx
./thread-system && ./thread-brew && ./thread-brew-cxx
```

Verify the compilers, binutils and GDB resolve under `/home/linuxbrew/.linuxbrew/opt`. Using the
system linker with brewed GCC can prevent it from loading GCC's LTO plugin. Record the ELF
interpreters and the libc paths resolved by each binary's own dynamic loader. The system binary
should use the distribution's libc. Its location varies by distribution and architecture. If the
Brew build targets Homebrew glibc, verify that it resolves libc inside `/home/linuxbrew/.linuxbrew`.
Investigate a mismatch before running the debugger. Limit runtime changes to the individual build or
session and keep the system loader and its configuration intact.

```sh
LC_ALL=C readelf -l ./thread-system | grep interpreter
LC_ALL=C readelf -l ./thread-brew | grep interpreter
LD_TRACE_LOADED_OBJECTS=1 ./thread-system
LD_TRACE_LOADED_OBJECTS=1 ./thread-brew
```

Use the shared GDB in both tests. At `checkpoint` all three threads should be live, with
thread-local values `11`, `22`, and `33`. Record the actual library path from GDB's
`Using host libthread_db library` message, if present. If GDB resolves values through its internal
TLS support, record that and any thread library load errors separately.
[GDB thread debugging](https://www.sourceware.org/gdb/current/onlinedocs/gdb.html/Threads.html)

```sh
debug_threads() (
  set -o pipefail
  target=$1
  gdb -nx -batch \
    -ex 'set debug libthread-db 1' \
    -ex 'break checkpoint' \
    -ex run \
    -ex 'info threads' \
    -ex 'thread apply all print tls_value' \
    --args "./$target" 2>&1 | tee "$target.gdb.log"
)
debug_threads thread-system && debug_threads thread-brew
```

If GDB cannot find `libthread_db.so.1`, use the loader output above to identify the target's libc.
Find the matching `libthread_db.so.1` in that glibc installation. Insert these commands before
`run`, replacing `/path/to/glibc` with the directory containing `libthread_db.so.1`. Trust only the
specific administrator-controlled directory for the session. Loading the library also depends on
compatibility with GDB's own runtime.
[GDB auto-loading of libthread_db](https://www.sourceware.org/gdb/current/onlinedocs/gdb.html/libthread_005fdb_002eso_002e1-file.html)

```gdb
add-auto-load-safe-path /path/to/glibc
set libthread-db-search-path /path/to/glibc:$sdir:$pdir
```

## VS Code Remote SSH

Check the host against Microsoft's Linux requirements first. If only glibc or libstdc++ is too old,
the helper can supply those libraries from shared Homebrew. It cannot upgrade the kernel. The helper
requires Bash and an x86-64 Linux host because it uses the x86-64 glibc loader. The client examples
use VS Code Stable and PowerShell on Windows.
[Linux requirements](https://code.visualstudio.com/docs/remote/linux) ·
[Legacy Linux workaround](https://code.visualstudio.com/docs/remote/faq#_can-i-run-vs-code-server-on-older-linux-distributions)

### Prepare the remote account

The administrator runs [provisioning](README.md#provision-and-verify) once per host. The shared
Brewfile includes `gcc` and `patchelf`. For an existing installation, repeat `apply` and `check`
with the updated manifest. Homebrew usually pulls in `glibc` as a dependency on older Linux hosts.
If `/home/linuxbrew/.linuxbrew/opt/glibc/lib/ld-linux-x86-64.so.2` is missing, the administrator can
run `owner_brew install glibc` using the
[Brew owner helper](README.md#deliberate-upgrades-and-removals), then repeat `check`.

Run the rest as the user who connects over SSH. The examples assume a checkout in `~/dotfiles` on
the remote host. If the checkout is private to the administrator, copy the three scripts from your
Windows checkout instead. Run these commands from the repository root in PowerShell. Replace
`linux-host` throughout with your SSH destination.

```powershell
ssh -T linux-host 'mkdir -p ~/dotfiles/setup/homebrew-shared'
scp setup/homebrew-shared/vscode-old-linux-setup.sh linux-host:dotfiles/setup/homebrew-shared/
scp setup/vscode-server.sh setup/vscode-extension.sh linux-host:dotfiles/setup/
```

On the remote host, prepare the runtime and let Remote SSH download its server on first connection.

```bash
bash ~/dotfiles/setup/homebrew-shared/vscode-old-linux-setup.sh
```

Alternatively, to preinstall and test the matching server, close active Remote SSH sessions because
the launcher patches Node. Run this from Windows PowerShell. Repeat after a client update if needed.

```powershell
$commit = (code --version)[1]
if ($commit -cnotmatch '^[0-9a-f]{40}$') { throw 'Check the commit in Help > About' }
ssh -T linux-host "bash ~/dotfiles/setup/homebrew-shared/vscode-old-linux-setup.sh $commit"
```

Both commands check that the wrapper can run `patchelf` 0.18+ and install the same two files in
`~/.config/homebrew-shared/vscode/`. The commit form also runs the
[server installer](../../vscode.md#recover-a-failed-remote-server-download), starts
`bin/code-server --version` and `node --version`, then verifies Node's ELF interpreter and RPATH.

### Verify the SSH environment

Enable the workaround only in this account's local `~/.bashrc`. If Stow manages that path, use a
host-local copy before editing it. The script prints the block below for you to insert **before the
first non-interactive return**. Replace earlier manual `VSCODE_SERVER_*` assignments so they cannot
override the wrapper. Interactive `conf.local.d` files run too late for Remote SSH.

```bash
if [[ -r "$HOME/.config/homebrew-shared/vscode/env.sh" ]]; then
  source "$HOME/.config/homebrew-shared/vscode/env.sh"
fi
```

From Windows PowerShell, check a fresh SSH command with the same destination as VS Code.

```powershell
ssh -T linux-host 'env | grep ^VSCODE_SERVER_'
ssh -T linux-host '~/.config/homebrew-shared/vscode/patchelf --version'
```

Expect a version such as `patchelf 0.19.3` and three exports. Here `$prefix` means
`/home/linuxbrew/.linuxbrew`.

- `VSCODE_SERVER_CUSTOM_GLIBC_LINKER` points to `$prefix/opt/glibc/lib/ld-linux-x86-64.so.2`.
- `VSCODE_SERVER_CUSTOM_GLIBC_PATH` is `$prefix/opt/glibc/lib:$prefix/opt/gcc/lib/gcc/current`.
- `VSCODE_SERVER_PATCHELF_PATH` points to `$HOME/.config/homebrew-shared/vscode/patchelf`.

In Windows VS Code, install **Remote - SSH** and run **Remote-SSH: Connect to Host...**. Choose the
same host and Linux. Once connected, follow the [C/C++ steps](#install-the-remote-extension).

### Repeated downloads of the same commit

Check **Remote-SSH: Show Log** and run the commit form above. A successful download can be followed
by a startup failure. The [server launcher][launcher] calls `patchelf` directly and can print
`Patching complete.` even after errors. If `patchelf` reports missing `GLIBC_*` or `GLIBCXX_*`
versions in the system libraries, check the third export. The wrapper runs `patchelf` through the
Homebrew glibc loader with `--library-path`. Keep `LD_LIBRARY_PATH` out of this setup so other
programs can continue to use their own runtime.

If the server download fails, see [download recovery](../../vscode.md). For a runtime directory
conflict, review the files, move the directory aside and rerun setup. To disable the workaround,
close Remote SSH, remove the local startup block and start a fresh session. Before removing
Homebrew, move any patched server payloads aside too. Their Node executables depend on the shared
loader.

To exercise the setup offline from a checkout on Linux x86-64, run
`bash setup/homebrew-shared/tests/vscode.Tests.sh`.

### Install the remote extension

In the connected VS Code window, open a terminal on the remote host. The
[extension installer](../../vscode.md#install-an-extension) needs `curl`, `jq` and `unzip`. Check
`command -v curl jq unzip`. The administrator can install `unzip` from the host repositories and run
`owner_brew install jq` if needed. To use the shared versions of curl and jq, run
`homebrew-shared-tool-path-prepend curl jq` after loading the
[shell helper](README.md#developer-setup). Choose a C/C++ extension version compatible with the
remote runtime and your VS Code client. The examples use `1.22.11`.

```bash
bash ~/dotfiles/setup/vscode-extension.sh ms-vscode.cpptools@1.22.11
```

If Marketplace is unreachable or the built-in installation returns `[object Object]`, use the Linux
x64 VSIX from [Microsoft's 1.22.11 release][cpptools] for this example.

```bash
release=https://github.com/microsoft/vscode-cpptools/releases/download/v1.22.11
bash ~/dotfiles/setup/vscode-extension.sh "$release/cpptools-linux-x64.vsix"
```

If the host cannot reach either service, download that VSIX on Windows and run **Extensions: Install
from VSIX...** in the connected window. Run `code --list-extensions --show-versions` on the remote
host and check for the chosen version of `ms-vscode.cpptools`. If you need to keep that version,
disable automatic updates for this extension on the remote host.

### Windows fallback with pipeTransport

The Windows C/C++ extension can use OpenSSH to launch GDB directly on the remote host without VS
Code Server. Open a **local** folder in Windows VS Code and put this in `.vscode/launch.json`. Set
the SSH destination and the remote `program` and `cwd` paths.
[Pipe transport](https://code.visualstudio.com/docs/cpp/pipe-transport)

```json
{
  "version": "0.2.0",
  "configurations": [
    {
      "name": "Remote Linux",
      "type": "cppdbg",
      "request": "launch",
      "program": "/home/user/bin/application",
      "cwd": "/home/user/bin",
      "stopAtEntry": true,
      "MIMode": "gdb",
      "miDebuggerArgs": "-nx",
      "pipeTransport": {
        "pipeCwd": "${workspaceFolder}",
        "pipeProgram": "C:\\Windows\\System32\\OpenSSH\\ssh.exe",
        "pipeArgs": ["-T", "user@linux-host"],
        "debuggerPath": "/usr/bin/gdb"
      }
    }
  ]
}
```

In a Remote SSH workspace, replace the entire `pipeTransport` property with
`"miDebuggerPath": "/usr/bin/gdb"` to run it directly in the existing remote session.

[launcher]: https://github.com/microsoft/vscode/blob/661626d0e72f97806550790a98fb87116c9db825/resources/server/bin/code-server-linux.sh
[cpptools]: https://github.com/microsoft/vscode-cpptools/releases/tag/v1.22.11
