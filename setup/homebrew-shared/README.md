# Shared Homebrew

| Host                | Brew owner  | Prefix                       |
| ------------------- | ----------- | ---------------------------- |
| Linux               | `linuxbrew` | `/home/linuxbrew/.linuxbrew` |
| Apple Silicon macOS | `macbrew`   | `/opt/homebrew`              |

Use an administrator-controlled checkout and edit its [Brewfile](Brewfile). The starter manifest
installs GCC, GNU GDB, Git, and curl. Keep
these owner accounts dedicated to package maintenance and limit developer access to reading and
running the tools.

On Linux, install the system compiler, standard build utilities, Perl, CA certificates, sudo, and
ACL utilities. Compatible system Git and curl are sufficient for the first installation. If either
tool is too old, the administrator can supply it in `/opt/bootstrap/bin`. Keep that directory and
its ancestors protected from developer writes. The installer and provisioning checks can use those
binaries through PATH. Homebrew chooses the Git and curl for its own package operations. If Bundle
reports that it cannot find a compatible tool on a legacy host, provide a compatible system package
or an existing brewed copy and retry `apply`. Before the first publication, the provisioner tests
brewed Git and curl over HTTPS as `linuxbrew`. See the [CentOS 7 guide](centos7.md) for real-host
validation.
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

A fresh dotfiles shell on a managed host starts neutral. Configuring a personal Brew identifies the
installation for `homebrew-path-prepend`. Child shells inherit an active selection. In interactive
Bash and Zsh, directories prepended by your `conf.d/local_paths.bash` or `conf.d/local_paths.zsh`
hook take precedence over inherited shared tools. Use `command -v` to see which executable will run.
In another Bash or Zsh configuration, source the published helper to make the shared commands
available in that shell.

```sh
. /etc/homebrew-shared/env.sh
homebrew-shared-tool-list
homebrew-shared-tool-path-prepend cmake ninja clangd
command -v cmake ninja clangd
homebrew-shared-tool-path-remove cmake
```

To select tools at every interactive startup on a managed host, put the
`homebrew-shared-tool-path-prepend` call in `~/.config/bash/conf.local.d/tools.bash` or
`~/.config/zsh/conf.local.d/tools.zsh`.

The list shows each executable's path and selection status. Use the displayed versioned GCC and G++
names for explicit compiler selection. Added formulae contribute executables from `bin` and `sbin`.
If names collide, starter commands take precedence, followed by Homebrew Bundle order. Selecting
several commands validates all names together. Removing the last command returns the shell to
neutral.

```sh
homebrew-shared-path-prepend
brew --prefix
homebrew-shared-path-remove
```

`homebrew-shared-path-prepend` activates the full shared installation. `homebrew-shared-path-remove`
clears either full or selected mode. To switch from a personal Brew, first run
`homebrew-path-remove`. To switch back, clear shared mode and run `homebrew-path-prepend` with your
personal installation configured. See [personal setup](../../stow.md#set-up-homebrew).

Full mode exposes linked commands in the prefix's `bin` and `sbin`. To select the published Linux
Git and curl explicitly, run `homebrew-shared-tool-path-prepend git curl`.

## Deliberate upgrades and removals

Test upgrades on a disposable copy of the target host before changing a shared installation.
Schedule an idle maintenance window and take a snapshot that covers the Brew owner state, prefix,
and `/etc/homebrew-shared`. On a legacy host, keep the known-good snapshot until users have retested
their builds. A Brewfile records dependencies while the snapshot captures installed versions and
links.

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
    homebrew-shared-tool-path-prepend cmake ninja clangd &&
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
