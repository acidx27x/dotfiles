# Shared Homebrew

| Host                | Brew owner  | Prefix                       |
| ------------------- | ----------- | ---------------------------- |
| Linux               | `linuxbrew` | `/home/linuxbrew/.linuxbrew` |
| Apple Silicon macOS | `macbrew`   | `/opt/homebrew`              |

Use an administrator-controlled checkout and edit its [Brewfile](Brewfile). The starter manifest
includes GCC, LLVM, GDB, CMake, Ninja, Git, curl, patchelf and Stow. On Linux it also installs GNU
binutils and LLD. Keep the Brew owner account dedicated to package maintenance. It owns the tools
and the shell helper sourced by developers. Other accounts need only read and execute access.

On Linux, install the system compiler, standard build utilities, Perl, CA certificates, sudo, and
ACL utilities. Compatible system Git and curl are sufficient for the first installation. If either
tool is too old, the administrator can supply it in `/opt/bootstrap/bin`. Keep that directory and
its ancestors protected from developer writes. During bootstrap, the provisioner adds that directory
to the Brew owner's PATH and passes the selected Git and curl paths to Homebrew for Bundle. Before
the first publication, it switches back to Homebrew's default tool selection and tests brewed Git
and curl over HTTPS as `linuxbrew`. See the [CentOS 7 guide](centos7.md) for real-host validation.
[Homebrew tool selection](https://github.com/Homebrew/brew/blob/HEAD/Library/Homebrew/utils/tool.sh)

On macOS, select working developer tools and run the administrator commands from a native arm64
shell. Install the Apple Command Line Tools to use the GCC bottle. The installer uses a prefix
prepared for `macbrew` and runs as that account with sudo disabled.
[Homebrew GCC formula](https://github.com/Homebrew/homebrew-core/blob/main/Formula/g/gcc.rb)

## Provision and verify

Run these commands from the repository root.

```sh
./setup/homebrew-shared/manage.sh plan
sudo ./setup/homebrew-shared/manage.sh apply
sudo ./setup/homebrew-shared/manage.sh check
```

`plan` previews prerequisites, conflicts, and changes without writes or downloads. On Linux it
checks the selected Git and curl versions and reports both if they are too old. Resolve ownership
conflicts before applying. Use a clean prefix or one already prepared for the dedicated owner.

`apply` takes an exclusive lock on the Brew owner's home directory. Use a filesystem that supports
directory locks. The script stages the manifest for the Brew owner even when the checkout is
private. It creates `$prefix/etc/homebrew-shared` before installation to mark the prefix as managed.
It publishes `env.sh` and `Brewfile` there after verification, leaving unchanged files in place. The
setup uses Homebrew's own formula directories and leaves the system PATH alone. `check` audits the
installed manifest, account, permissions, executables and versions. It reports unapplied edits in
the checkout.

After bootstrap, `apply` skips the compiler link tests and, on Linux, the GitHub connectivity
probes. Each run still invokes Bundle and verifies permissions and tools. Installing new
dependencies can require network access or a working compiler.

The script skips automatic metadata updates, cleanup, and routine upgrades. Installation of a new
entry can still upgrade a required dependency. Review the version changes printed by `apply`,
including after a failure. Fix the reported problem and rerun `apply`. Keep the managed directory in
place while recovering so dotfiles shells skip the incomplete prefix.
[Homebrew Bundle documentation](https://docs.brew.sh/Brew-Bundle-and-Brewfile)

If `plan` reports `/etc/paths.d/homebrew`, inspect it before offering the shared tools on macOS.
System `path_helper` can add its entries in ordinary login shells. The administrator controls that
file and the system login PATH.

## Developer setup

For the optional VS Code Remote SSH workaround, see [CentOS 7 setup](centos7.md#vs-code-remote-ssh).

A fresh dotfiles shell on a managed host starts neutral. In another Bash or Zsh configuration,
source the helper once. The examples below use `prefix` for the shared installation, including in
partial mode where `HOMEBREW_PREFIX` is unset.

```sh
case $OSTYPE in
  linux*) prefix=/home/linuxbrew/.linuxbrew ;;
  darwin*) prefix=/opt/homebrew ;;
esac
. "$prefix/etc/homebrew-shared/env.sh"
```

### Select individual formulae

```sh
homebrew-shared-tool-list
homebrew-shared-tool-path-prepend git curl
command -v git curl
homebrew-shared-tool-path-remove curl
homebrew-shared-path-remove
```

Selection prepends the existing `bin` and `sbin` directories under `$prefix/opt/<formula>`. For
example, selecting `llvm` exposes `clangd` alongside the other LLVM tools. Homebrew maintains the
`opt` paths across upgrades. The list includes installed dependencies with executable directories.
It shows the formula, its path and whether it is available, selected or linked in full mode.

The helper checks all requested names before changing `PATH`. Earlier arguments take precedence over
later ones and previous selections. Removing the last explicit formula returns to neutral if no
toolchain is active. Child shells inherit selections. In interactive Bash and Zsh, directories
prepended by `conf.d/local_paths.bash` or `conf.d/local_paths.zsh` take precedence over inherited
tools. Use `command -v` to check the result.

For a persistent interactive selection, put the `homebrew-shared-tool-path-prepend` call in
`~/.config/bash/conf.local.d/tools.bash` or `~/.config/zsh/conf.local.d/tools.zsh`.

### Select a compiler

```sh
homebrew-shared-tool-path-prepend cmake ninja
homebrew-shared-toolchain gcc
"$CC" --version
"$CXX" --version
homebrew-shared-toolchain llvm
command -v clang clang++ clangd
homebrew-shared-path-remove
```

A toolchain sets `CC` and `CXX` to absolute paths and puts its tools first. Use `"$CC"` and `"$CXX"`
for direct builds. Unversioned `gcc` and `g++` can still resolve to system compilers. Switching
profiles replaces the compiler paths and keeps explicitly selected formulae such as CMake and Ninja.
Clearing shared mode restores the previous compiler variables.

| Profile | C and C++ drivers                   | Extra tools on Linux              |
| ------- | ----------------------------------- | --------------------------------- |
| `gcc`   | Newest matching `gcc-N` and `g++-N` | GNU `as` and `ld` from `binutils` |
| `llvm`  | `clang` and `clang++`               | LLD from `lld`                    |

On Linux, use the GCC profile for builds so the linker can load the compiler's plugins. Selecting
the `gcc` formula alone leaves the system linker in use on a neutral host. The LLVM profile makes
LLD available. To [select the linker](https://clang.llvm.org/docs/Toolchain.html#linker), pass
`-fuse-ld=lld` at link time. macOS uses the platform developer tools for linking. The profiles leave
library paths and linker flags under project control.

### Run a build with a temporary toolchain

From a CMake project, select any shared build tools you need, then run each command with the desired
compiler. Use separate build directories because
[CMake caches the compiler on first configuration](https://cmake.org/cmake/help/latest/envvar/CC.html).

```sh
homebrew-shared-tool-path-prepend cmake ninja
homebrew-shared-run gcc -- cmake -S . -B build-gcc -G Ninja
homebrew-shared-run gcc -- cmake --build build-gcc
homebrew-shared-run llvm -- cmake -S . -B build-llvm -G Ninja
homebrew-shared-run llvm -- cmake --build build-llvm
homebrew-shared-path-remove
```

`homebrew-shared-run gcc|llvm -- COMMAND [ARG...]` activates the profile in a subshell, forwards
arguments and returns the command's exit status. Your shell keeps its original compiler and tool
selections. Use `homebrew-shared-run gcc -- sh -c '"$CC" --version'` to expand `$CC` inside that
environment.

### Find project libraries

If the project needs the installed `openssl@3` formula, use the shared `prefix` from above.
[`CMAKE_PREFIX_PATH`](https://cmake.org/cmake/help/latest/envvar/CMAKE_PREFIX_PATH.html) gives CMake
the formula root to search for headers, libraries and package configuration. `PKG_CONFIG_PATH`
points `pkg-config` at the directory containing the formula's `.pc` files.

```sh
(
  export CMAKE_PREFIX_PATH="$prefix/opt/openssl@3"
  export PKG_CONFIG_PATH="$prefix/opt/openssl@3/lib/pkgconfig"
  homebrew-shared-tool-path-prepend cmake ninja &&
    homebrew-shared-run gcc -- cmake -S . -B build-openssl -G Ninja &&
    homebrew-shared-run gcc -- cmake --build build-openssl
)
```

The parentheses keep both settings local to this build. If the project already uses other prefixes,
append the existing values with a colon. These variables affect dependency discovery. Keep runtime
library settings specific to the target.

### Activate full Homebrew

```sh
homebrew-shared-path-prepend
brew --prefix
homebrew-shared-path-remove
```

Full mode clears individual selections and the toolchain, then loads `brew shellenv` and the
prefix's linked `bin` and `sbin` commands. Selecting a formula or toolchain from full mode switches
to partial mode. `homebrew-shared-path-remove` clears either mode.

To switch from a personal Brew, first run `homebrew-path-remove`. To switch back, clear shared mode
and run `homebrew-path-prepend` with your personal installation configured. See
[personal setup](../../stow.md#set-up-homebrew).

## Deliberate upgrades and removals

Test upgrades on a disposable copy of the target host before changing a shared installation.
Schedule an idle maintenance window and take a snapshot that covers the Brew owner state and prefix.
On a legacy host, keep the known-good snapshot until users have retested their builds. A Brewfile
records dependencies while the snapshot captures installed versions and links.

Run these assignments and the function in the same shell. The function invokes Brew by its published
absolute path with the system PATH. Homebrew selects its own Git and curl.

```sh
case $(uname -s) in
  Linux)
    brew_owner=linuxbrew
    brew_home=/home/linuxbrew
    brew_prefix=/home/linuxbrew/.linuxbrew
    ;;
  Darwin)
    brew_owner=macbrew
    brew_home=/Users/macbrew
    brew_prefix=/opt/homebrew
    ;;
esac
owner_brew() {
  sudo -u "$brew_owner" /usr/bin/env -i HOME="$brew_home" USER="$brew_owner" \
    LOGNAME="$brew_owner" PATH=/usr/bin:/bin:/usr/sbin:/sbin HOMEBREW_NO_SUDO=1 \
    HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_INSTALL_CLEANUP=1 \
    /bin/bash -c 'cd /usr && exec "$@"' -- "$brew_prefix/bin/brew" "$@"
}
```

Apply manifest edits first. Record the version list before and after the staged upgrade, then rerun
provisioning and repeat the smoke tests on the staged host.

```sh
owner_brew list --versions
owner_brew update
owner_brew bundle upgrade --file="$brew_prefix/etc/homebrew-shared/Brewfile"
owner_brew list --versions
sudo ./setup/homebrew-shared/manage.sh apply
sudo ./setup/homebrew-shared/manage.sh check
```

Removing a line from the manifest leaves the formula installed. To remove an unused formula, first
publish the edited manifest, confirm that projects and other formulae can do without it, then run
`owner_brew uninstall FORMULA` with its name. Reapply and check the installation. If an upgrade or
removal breaks a legacy host, stop package maintenance, restore the snapshot paths together at their
original locations, run `check`, and repeat the developer smoke tests.

## Uninstall shared Homebrew

**This permanently deletes everything in the prefix**, including packages and data that predate this
setup, the shared helper and the published Brewfile. Back up the prefix and stop builds and services
that use it. A Linux executable linked to Homebrew's loader or glibc can stop running when the
prefix disappears. See the [runtime checks](centos7.md#build-and-debug-a-threaded-program). Run
`homebrew-shared-path-remove` in active developer shells before removal.

```sh
sudo ./setup/homebrew-shared/manage.sh uninstall
```

Confirm by typing the displayed prefix exactly (`/home/linuxbrew/.linuxbrew` on Linux or
`/opt/homebrew` on macOS). Press Enter without typing anything to cancel. The command shares the
`apply` lock and requires the dedicated owner and `$prefix/etc/homebrew-shared/.bootstrap-complete`
marker. It refuses symlinked prefixes and mounts at or below the prefix. It works even if the `brew`
executable is missing.

The owner account, its home directory, external caches and `/opt/bootstrap` remain. If removal stops
while deleting packages, fix the reported issue and rerun `uninstall` while the marker is present.
Run `apply` and `check` to reinstall from the repository Brewfile.

## Verify developer access

From two ordinary accounts with no checkout access, source the helper and verify that the commands
run. Include a real noninteractive SSH command and repeat after the staged upgrade.

```sh
check_developer() {
  ssh "$1@host" '
    case $OSTYPE in
      linux*) prefix=/home/linuxbrew/.linuxbrew ;;
      darwin*) prefix=/opt/homebrew ;;
    esac
    . "$prefix/etc/homebrew-shared/env.sh" &&
    homebrew-shared-tool-path-prepend cmake ninja llvm &&
    test "$(command -v cmake)" = "$prefix/opt/cmake/bin/cmake" &&
    cmake --version && ninja --version && clangd --version
  '
}
check_developer developer1 && check_developer developer2
```

In each ordinary account, use `test -w PATH` to check effective write access to the manifest,
helper, and all ancestors of the prefix and formula directories. The test should fail for every
path. Inspect each formula link with `readlink` and `realpath`. Use `test -w` on intermediate paths,
the resolved executable, and their parent directories. Parent write access allows replacement even
when the file itself is read-only. Inspect ACLs along these paths as administrator using `getfacl`
on Linux or `ls -lde` on macOS.
