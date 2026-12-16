# Shared toolchain on CentOS 7.9

Run acceptance checks on a disposable x86-64 guest booted into its CentOS 7 kernel. A container uses
the host kernel. Record `uname -rm`, `cat /etc/centos-release`, and `getconf GNU_LIBC_VERSION`.
CentOS 7.9 ships with glibc 2.17 and a 3.10 kernel. Homebrew can provide its own runtime on older
Linux hosts, with compatibility varying by formula. Keep a recoverable snapshot and stage changes on
the same kernel and architecture as the shared host.
[Homebrew Linux support tiers](https://docs.brew.sh/Support-Tiers)

## Bootstrap

1. Prepare trusted CentOS 7.9 package repositories and update the host's CA trust. Install the
   system C and C++ compilers and headers, Git, curl, Perl, sudo, make, binutils, ACL tools, and
   standard build utilities. Check the system toolchain even if you intend to use Brew's GCC for
   projects.
2. Provide compatible Git and curl in `/opt/bootstrap/bin` when the stock versions fall below
   Homebrew's minimums. Use builds that run on glibc 2.17 and kernel 3.10, with their runtime
   dependencies, Git HTTPS helper, and a working trust store. Keep the bootstrap tree under
   administrator control and verify its packages against their published checksums. The provisioning
   preflight runs the compiler and tests curl/TLS and Git HTTPS in the Brew owner's effective
   environment. During bootstrap, the provisioner passes the selected Git and curl paths to Homebrew
   for Bundle.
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
interpreters and the libc paths resolved by each inferior's own dynamic loader. The system binary
should resolve libc under `/lib64`, and the Brew-linked binary should resolve libc inside
`/home/linuxbrew/.linuxbrew`. Investigate a mismatch before running the debugger. Apply runtime
changes to the individual build or session and keep the system loader and its configuration intact.

```sh
readelf -l ./thread-system | grep interpreter
readelf -l ./thread-brew | grep interpreter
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

If the system-linked target needs the CentOS thread library, retry that session with these GDB
commands inserted before `run`. A load still depends on compatibility with GDB's own runtime. For
the Brew-linked target, investigate the matching Brew glibc directory if default discovery fails.
Trust only the specific administrator-controlled path for the session.
[GDB auto-loading of libthread_db](https://www.sourceware.org/gdb/current/onlinedocs/gdb.html/libthread_005fdb_002eso_002e1-file.html)

```gdb
add-auto-load-safe-path /lib64
set libthread-db-search-path /lib64:$sdir:$pdir
```

## VS Code Remote SSH

This workaround targets a Windows VS Code Stable client and a CentOS 7 x86-64 host with Bash.
Microsoft lists kernel 4.18+, glibc 2.28+ and GLIBCXX_3.4.25 as prerequisites. Homebrew supplies the
libraries. The stock 3.10 kernel still puts CentOS 7 outside official support.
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
CentOS. If the checkout is private to the administrator, copy the three scripts from your Windows
checkout instead. From the repository root in PowerShell, replace `centos7` with your SSH
destination.

```powershell
ssh -T centos7 'mkdir -p ~/dotfiles/setup/homebrew-shared'
scp setup/homebrew-shared/vscode.sh centos7:dotfiles/setup/homebrew-shared/
scp setup/vscode-server.sh setup/vscode-extension.sh centos7:dotfiles/setup/
```

On CentOS, prepare the runtime and let Remote SSH download its own server on first connection.

```bash
bash ~/dotfiles/setup/homebrew-shared/vscode.sh
```

Alternatively, to preinstall and test the matching server, close active Remote SSH sessions because
the launcher patches Node. Run this from Windows PowerShell. Repeat after a client update if needed.

```powershell
$commit = (code --version)[1]
if ($commit -cnotmatch '^[0-9a-f]{40}$') { throw 'Check the commit in Help > About' }
ssh -T centos7 "bash ~/dotfiles/setup/homebrew-shared/vscode.sh $commit"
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
ssh -T centos7 'env | grep ^VSCODE_SERVER_'
ssh -T centos7 '~/.config/homebrew-shared/vscode/patchelf --version'
```

Expect a version such as `patchelf 0.19.3` and three exports. Here `$prefix` means
`/home/linuxbrew/.linuxbrew`.

- `VSCODE_SERVER_CUSTOM_GLIBC_LINKER` points to `$prefix/opt/glibc/lib/ld-linux-x86-64.so.2`.
- `VSCODE_SERVER_CUSTOM_GLIBC_PATH` is `$prefix/opt/glibc/lib:$prefix/opt/gcc/lib/gcc/current`.
- `VSCODE_SERVER_PATCHELF_PATH` points to `$HOME/.config/homebrew-shared/vscode/patchelf`.

In Windows VS Code, install **Remote - SSH** and run **Remote-SSH: Connect to Host...**. Choose the
same host and Linux. Once connected, follow the [C/C++ steps](#install-cc-on-centos-7).

### Repeated downloads of the same commit

Check **Remote-SSH: Show Log** and run the commit form above. A successful download can be followed
by a startup failure. The [server launcher][launcher] calls `patchelf` directly and can print
`Patching complete.` even after errors. If `patchelf` reports missing `GLIBC_*` or `GLIBCXX_*`
versions under `/lib64`, check the third export. The wrapper runs `patchelf` through the Homebrew
glibc loader with `--library-path`. Keep `LD_LIBRARY_PATH` out of this setup so other programs can
continue to use their own runtime.

If the server download fails, see [download recovery](../../vscode.md). For a runtime directory
conflict, review the files, move the directory aside and rerun setup. To disable the workaround,
close Remote SSH, remove the local startup block and start a fresh session. Before removing
Homebrew, move any patched server payloads aside too. Their Node executables depend on the shared
loader.

To exercise the setup offline from a checkout on Linux x86-64, run
`bash setup/homebrew-shared/tests/vscode.Tests.sh`.

### Install C/C++ on CentOS 7

In the connected VS Code window, open an integrated terminal on CentOS. The
[extension installer](../../vscode.md#install-an-extension) needs `curl`, `jq` and `unzip`. Check
`command -v curl jq unzip`. The administrator can install `unzip` from the host repositories and run
`owner_brew install jq` if needed. To use the shared versions of curl and jq, run
`homebrew-shared-tool-path-prepend curl jq` after loading the
[shell helper](README.md#developer-setup).

```bash
bash ~/dotfiles/setup/vscode-extension.sh ms-vscode.cpptools@1.22.11
```

If Marketplace is unreachable or the built-in installation returns `[object Object]`, use the Linux
x64 VSIX from [Microsoft's 1.22.11 release][cpptools]. This download worked on CentOS 7.

```bash
release=https://github.com/microsoft/vscode-cpptools/releases/download/v1.22.11
bash ~/dotfiles/setup/vscode-extension.sh "$release/cpptools-linux-x64.vsix"
```

If the host cannot reach either service, download that VSIX on Windows and run **Extensions: Install
from VSIX...** in the connected window. Check that `code --list-extensions --show-versions` on
CentOS includes `ms-vscode.cpptools@1.22.11`. Keep automatic updates disabled for this extension on
the remote host.

### Windows fallback with pipeTransport

The other working setup uses the Windows C/C++ extension and OpenSSH to launch GDB directly on
CentOS, independently of VS Code Server. Open a **local** folder in Windows VS Code and put this in
`.vscode/launch.json`. Set the SSH destination and the remote `program` and `cwd` paths.
[Pipe transport](https://code.visualstudio.com/docs/cpp/pipe-transport)

```json
{
  "version": "0.2.0",
  "configurations": [
    {
      "name": "CentOS 7",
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
        "pipeArgs": ["-T", "user@centos7"],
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
