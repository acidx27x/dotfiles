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
   environment. Homebrew chooses the tools used by Bundle. If it reports that no compatible system
   or brewed copy is available, provide compatible system packages from trusted repositories or an
   existing brewed installation before retrying `apply`.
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

## Optional VS Code troubleshooting prompt

The VS Code Server requirements include kernel 4.18 or later. A custom sysroot can provide newer
runtime libraries, while syscall support still comes from the remote kernel. Verify shell builds and
GDB first, then test the editor separately on the staged guest.
[VS Code Remote Development FAQ](https://code.visualstudio.com/docs/remote/faq#_can-i-run-vs-code-server-on-older-linux-distributions)

> Diagnose my VS Code Remote SSH failure on CentOS 7.9. Compare the remote kernel, glibc, and
> libstdc++ with the requirements for the exact client and server versions. Use the Remote SSH
> output, a noninteractive SSH command, and the standalone CMake, clangd, and GDB checks to locate
> the failing layer. If the editor connects but native debugging fails, identify the debugger
> adapter, GDB path, target ELF interpreter, and the loaded `libthread_db`. Suggest a reversible
> per-user or per-project fix and preserve the system runtime.
