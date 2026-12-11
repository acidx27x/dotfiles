# Shared Homebrew

| Host                | Brew owner  | Prefix                       |
| ------------------- | ----------- | ---------------------------- |
| Linux               | `linuxbrew` | `/home/linuxbrew/.linuxbrew` |
| Apple Silicon macOS | `macbrew`   | `/opt/homebrew`              |

Use an administrator-controlled checkout and edit its [Brewfile](Brewfile). The starter manifest
installs GCC, LLVM, CMake, Ninja, and Stow, plus GNU GDB on Linux. Keep these owner accounts
dedicated to package maintenance and limit developer access to reading and running the tools.

On Linux, install the system compiler, standard build utilities, CA certificates, sudo, and ACL
utilities. If the system Git or curl is too old, provision compatible versions in
`/opt/bootstrap/bin` and keep that directory and its ancestors protected from developer writes. See
the [CentOS 7 guide](centos7.md) for bootstrap and real-host validation.

On macOS, select working developer tools and run the administrator commands from a native arm64
shell. Install the Apple Command Line Tools to use the GCC bottle. The installer uses a prefix
prepared for `macbrew` and runs as that account with sudo disabled.
[Homebrew GCC formula](https://github.com/Homebrew/homebrew-core/blob/main/Formula/g/gcc.rb)

## Provision and verify

Run from the repository root.

```sh
./setup/homebrew-shared/manage.sh plan
sudo ./setup/homebrew-shared/manage.sh apply
sudo ./setup/homebrew-shared/manage.sh check
```

`plan` previews prerequisites, conflicts, and changes without writes or downloads. Resolve ownership
conflicts before applying. Use a clean prefix or one already prepared for the dedicated owner.

`apply` serializes provisioning and stages a readable copy of the manifest for the Brew owner,
including when the checkout is private. It marks the prefix managed before installation and
publishes `/etc/homebrew-shared/env.sh`, `Brewfile`, and the command links after verification.
`check` audits the installed manifest, account, permissions, executable links, and versions. It also
reports when edits to the checkout still need to be applied.

The script skips automatic metadata updates, cleanup, and routine upgrades. Installation of a new
entry can still upgrade a required dependency. Review the version changes printed by `apply`,
including after a failure. Fix the reported problem and rerun `apply`. Keep the managed directory in
place while recovering so dotfiles shells skip the incomplete prefix.
[Homebrew Bundle documentation](https://docs.brew.sh/Brew-Bundle-and-Brewfile)

If `plan` reports `/etc/paths.d/homebrew`, inspect it before offering the shared tools on macOS.
System `path_helper` can add its entries in ordinary login shells. The administrator controls that
file and the system login PATH.

## Developer setup

Put this snippet in your Bash or Zsh configuration. Keep the `use` line to opt in on shell startup
or run it when you need the tools.

```sh
if [ -r /etc/homebrew-shared/env.sh ]; then
  . /etc/homebrew-shared/env.sh
  brew-tools use cmake ninja clangd
fi
```

- `brew-tools list` shows available paths and the active selections. Use the displayed versioned GCC
  and G++ command names when choosing compilers explicitly.
- Added formulae contribute their executable commands from `bin` and `sbin`. If names collide, the
  starter commands take precedence, followed by the order returned by Homebrew Bundle.
- `brew-tools use cmake ninja clangd` prefers those commands and passes the selection to child
  processes. Missing commands produce a warning while available commands are enabled.
- `brew-tools remove cmake` removes the selection for CMake. A system or personal copy may then
  become visible.
- `brew-tools full` activates Homebrew's standard shell environment. In full mode, `remove` reports
  `remove is available only in selected mode`. Use `brew-tools use` with the desired commands to
  return to selected mode.

## Deliberate upgrades and removals

Test upgrades on a disposable copy of the target host before changing a shared installation.
Schedule an idle maintenance window and take a snapshot that covers the Brew owner state, prefix,
and `/etc/homebrew-shared`. On a legacy host, keep the known-good snapshot until users have retested
their builds. A Brewfile records dependencies while the snapshot captures installed versions and
links.

Set these variables for Linux. On macOS, set the owner, home, and prefix to `macbrew`,
`/Users/macbrew`, and `/opt/homebrew`, and leave `brew_bootstrap` empty.

```sh
brew_owner=linuxbrew
brew_home=/home/linuxbrew
brew_prefix=/home/linuxbrew/.linuxbrew
brew_bootstrap=/opt/bootstrap/bin
brew_path="${brew_bootstrap:+$brew_bootstrap:}/usr/bin:/bin:/usr/sbin:/sbin"

owner_brew() {
  sudo -u "$brew_owner" /usr/bin/env -i HOME="$brew_home" USER="$brew_owner" \
    LOGNAME="$brew_owner" PATH="$brew_path" HOMEBREW_NO_SUDO=1 \
    HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_INSTALL_CLEANUP=1 \
    HOMEBREW_GIT_PATH="$(PATH="$brew_path" command -v git)" \
    HOMEBREW_CURL_PATH="$(PATH="$brew_path" command -v curl)" \
    /bin/bash -c 'cd /usr && exec "$@"' -- "$brew_prefix/bin/brew" "$@"
}
```

Apply manifest edits first. Record the version list before and after the staged upgrade, then
republish the command links and repeat the smoke tests on the staged host.

```sh
owner_brew list --versions
owner_brew update
owner_brew bundle upgrade --file=/etc/homebrew-shared/Brewfile
owner_brew list --versions
sudo ./setup/homebrew-shared/manage.sh apply
sudo ./setup/homebrew-shared/manage.sh check
```

Removing a line from the manifest leaves the formula installed. To remove an unused formula, first
publish the edited manifest, confirm that projects and other formulae can do without it, then run
`owner_brew uninstall FORMULA` with its name. Reapply and check the installation. If an upgrade or
removal breaks a legacy host, stop package maintenance, restore the snapshot paths together at their
original locations, run `check`, and repeat the developer smoke tests.

## Verify developer access

From two ordinary accounts with no checkout access, source the helper and verify that the commands
run. Include a real noninteractive SSH command and repeat after the staged upgrade.

```sh
check_developer() {
  ssh "$1@host" '
    . /etc/homebrew-shared/env.sh &&
    brew-tools use cmake ninja clangd &&
    test "$(command -v cmake)" = /etc/homebrew-shared/tools/cmake/cmake &&
    cmake --version && ninja --version && clangd --version
  '
}
check_developer developer1 && check_developer developer2
```

In each ordinary account, use `test -w PATH` to check effective write access to the manifest,
helper, and all ancestors of the prefix and command links. The test should fail for every path.
Inspect each command link with `readlink` and `realpath`. Use `test -w` on intermediate paths, the
resolved executable, and their parent directories. Parent write access allows replacement even when
the file itself is read-only. Inspect ACLs along these paths as administrator using `getfacl` on
Linux or `ls -lde` on macOS.
