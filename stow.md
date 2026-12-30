# Dotfiles with GNU Stow

This repository stores configuration files as GNU Stow packages and creates symbolic links in your
home directory. `setup/stow.sh` provides the supported package/profile interface while GNU Stow
remains the deployment engine and the package directory layout remains authoritative.

## Install GNU Stow

```bash
# Debian / Ubuntu
sudo apt install stow

# Arch Linux
sudo pacman -S stow

# macOS
brew install stow
```

Files in a package mirror their target paths under `$HOME`. For example,
`nvim/.config/nvim/init.lua` becomes `~/.config/nvim/init.lua`.

## Deployment Wrapper

`setup/stow.sh` requires GNU Stow and Perl. It resolves the repository from its own path, targets
`$HOME`, and isolates Stow from user `.stowrc` options. By default, the wrapper runs a separate
preflight before applying changes. `--skip-preflight` skips that preview. The apply pass still
checks for conflicts before changing links. If apply fails after making changes, resolve the error
and retry the same operation.

### Deploy Packages

Deploy adds the selected packages. Use `--dry-run` to preview any action.

```bash
./setup/stow.sh deploy --package git,nvim --dry-run
./setup/stow.sh deploy --package git,nvim
```

### Keep Target Directories Real with `--no-folding`

The wrapper enables `--no-folding` for every operation. Applications can write machine-local files
next to the individual links in a real target directory. For example, keep Neovim's executable
overrides in `~/.config/nvim/lua/local_paths.lua`. The package deploys its tracked
`nvim-pack-lock.json`.

If a previous bare Stow command folded a target directory into one link, inspect the package for
machine-local files written through it. Save those files before converting the package, then put
them back in the real target directory. For example, from the repository root:

```bash
./setup/stow.sh restow --package nvim --dry-run
./setup/stow.sh restow --package nvim
```

An older deployment may also have linked just `lua/local_paths.lua`. Check its destination with
`readlink ~/.config/nvim/lua/local_paths.lua`. If it points into this checkout, back up the contents
outside the checkout, remove that single link and restore the backup as a regular file in the
target's real `lua` directory. Restow skips this path once the ignore rule is in place.

When using bare Stow for migration or diagnosis, use `--no-folding` for packages that keep local or
generated files alongside configuration. This includes `codex`, `bash`, `zsh`, `nvim`, `zed`,
`brew`, `mise`, `htop`, `atuin`, `broot`, and `worktrunk`.

### Deploy Profiles

A plain deploy uses the tracked `linux` or `macos` profile for the detected platform. To select a
profile explicitly, use its basename under `stow/profiles/`.

```bash
./setup/stow.sh deploy --profile linux
```

A profile lists one package per line with optional blank lines and full-line comments. Use a single
`--profile` or one or more `--package` options. Package values support comma-separated names without
empty entries. The wrapper deduplicates names and validates each selection before Stow runs.

### Remove or Refresh Packages

Undeploy removes only the selected package links and leaves unrelated packages in place. Complete
removal requires the explicit `--all` option. If a destination was replaced with a regular file or a
foreign symlink, undeploy preserves it and can still succeed. Deploy and restow report a conflict at
that destination.

```bash
./setup/stow.sh undeploy --package nvim
./setup/stow.sh undeploy --profile linux
./setup/stow.sh undeploy --all
```

Restow removes and recreates only the selected package links. Use it after adding, moving, or
deleting files inside a package:

```bash
./setup/stow.sh restow --package nvim
```

Removal planning scans the target tree without following directory symlinks, so restow and undeploy
also remove old links beneath source subdirectories that were deleted or renamed. On macOS, the
wrapper excludes `~/Library/Group Containers` from deployment and removal. It skips directories that
deny access, such as `~/.Trash`, with a warning and leaves their links in place. Other
directory-reading errors still abort the operation. Only relative links into the affected package at
the corresponding source path are owned by the wrapper. Foreign links and links belonging to
unselected packages are preserved, including dangling ones. If deploy or restow would need to
replace or unfold an unselected package's link, preflight reports a conflict; select that package
too when its conversion is intended.

The package directory itself must still exist. If it has already been removed, restore it before
undeploying. `--all` and `--replace` operate only on currently recognized packages.

### Replace the Complete Selection

`--replace` explicitly removes links belonging to every recognized Stow package and then deploys the
requested selection in one Stow transaction. It is valid only with `deploy`:

```bash
./setup/stow.sh deploy --profile linux --replace
```

Ordinary deploy, undeploy, and restow operations do not use an active-package database. Stow
determines link ownership from the package directories and target links.

### Package Validation

Top-level directories are selectable except for the wrapper's explicit exclusions, which include
`brave`, `setup`, `windows`, and `wsl`. A selectable package can be deployed with `--package` even
if it is absent from the platform profile. For WSL's additional configuration, see
[the WSL guide](wsl/README.md).

### Ignore Rules

The wrapper reads `stow/.stow-global-ignore`, which the `stow` package also links to
`~/.stow-global-ignore` for bare Stow. It excludes repository metadata, Markdown documentation,
editor backups, `stow/profiles/`, and Neovim's `lua/local_paths.lua`. The managed
`codex/.codex/AGENTS.md` is linked. The global rules also skip Podman's `~/.local/share/containers`
during removal planning.

A package's `.stow-local-ignore` takes precedence. The `brew` package repeats the Podman rule and
excludes Homebrew's generated `trust.json` and `trust.json.lock`.

Stow ignores `~/.config/htop/htop_history`. Restowing leaves any old history link in place. If
`ls -l ~/.config/htop/htop_history` shows a symlink to this checkout's history file, close htop,
copy the file's contents to a temporary file beside the link, then move that copy over the link.
Leave regular files and links to other destinations alone.

## Add Existing Dotfiles

Move the files you want to track to their corresponding paths in the package. For example, move
`~/.zshrc` to `zsh/.zshrc`, then preview and deploy `zsh`. Keep machine-local settings at their
target paths.

## Resolve Conflicts

If a file already exists at the target location, back it up before running Stow:

```bash
mv ~/.zshrc ~/.zshrc.backup
./setup/stow.sh deploy --package zsh
```

The wrapper deliberately does not expose Stow's adoption or override features. It will not move an
unmanaged target into the repository or replace one. Inspect and resolve each conflict explicitly,
rerun with `--dry-run`, and then apply it.

## Set Up Homebrew

Homebrew setup supports Linux and Apple Silicon macOS. On a Mac, run it from a native arm64 shell.
Intel Homebrew installations under `/usr/local` are outside the supported configuration.

Run the Homebrew setup to install missing entries from the global Brewfile. It uses the official
installer to set up Homebrew and Stow's `--no-folding` option to link the `brew` package as needed.
Run it as the account that will manage Homebrew. On a fresh system, setup may ask for `sudo` once to
create a missing standard prefix for that account.

```bash
./setup/homebrew.sh --dry-run
./setup/homebrew.sh
```

The setup scripts are executable. On macOS, direct invocation uses Bash through the shebang; running
`bash ./setup/homebrew.sh` is equivalent.

The package is linked into `~/.config/homebrew`. The repository's `brew.env` tells Homebrew Bundle
to skip its upgrade pass by default. Use `brew bundle -g` to install missing entries from the global
`Brewfile` and `brew bundle upgrade -g` when you want to upgrade installed entries. Homebrew can
still upgrade a dependency if a new installation requires it.

The official installer runs as your account with sudo disabled. If an existing prefix is unwritable,
ask the administrator to check its ownership and permissions. Setup rejects prefixes that put its
writes in system command directories.

The standard prefix is `/home/linuxbrew/.linuxbrew` on Linux and `/opt/homebrew` on Apple Silicon
macOS. An `etc/homebrew-shared` directory inside that prefix reserves it for shared use. To run
personal setup on either managed host, leave shared mode with `homebrew-shared-path-remove` if
active, then point setup at a separate, existing installation. Adjust the path to your own
executable.

```sh
export HOMEBREW_BREW_FILE="$HOME/.linuxbrew/bin/brew"
./setup/homebrew.sh --dry-run
./setup/homebrew.sh
```

You can also configure `HOMEBREW_PREFIX` to point to the personal prefix. A link or wrapper that
leads back to the shared installation is rejected. On a managed host, use
`homebrew-tool-path-prepend llvm` to add just the personal LLVM tools. Child Bash and Zsh shells
inherit that selection. Use `homebrew-path-remove` to clear it. For shared tools, see the
[shared Homebrew guide](setup/homebrew-shared/README.md).

## Set Up Rust

The Rust setup follows the paths exported by the Bash and Zsh configurations:

| Variable             | Path               |
| -------------------- | ------------------ |
| `RUST_HOME`          | `/opt/rust`        |
| `RUSTUP_HOME`        | `/opt/rust/rustup` |
| `CARGO_HOME`         | `/opt/rust/cargo`  |
| `CARGO_INSTALL_ROOT` | `/opt/rust`        |

Preview the setup, then install or update the stable toolchain with rustup's default profile:

```bash
./setup/rust.sh --dry-run
./setup/rust.sh
```

Direct invocation works on macOS; `bash ./setup/rust.sh` is equivalent.

The apply step may ask for `sudo` only when it needs to create `/opt/rust`; the directory is then
owned by the current user. Rustup is invoked with `--no-modify-path`, because the shell configs
already add `/opt/rust/bin` and `/opt/rust/cargo/bin` to `PATH`.

The script does not install extra versioned or nightly toolchains, targets, or Cargo binaries.
Declare those separately before treating them as portable bootstrap dependencies.

## Set Up Codex

Codex setup deploys three kinds of files:

- `codex/config.toml` is the portable base installed at `/etc/codex/config.toml`.
- `codex/.codex/AGENTS.md` is linked into `~/.codex` by Stow.
- `codex/.codex/agents/` contains the global roles `explorer`, `reviewer`, and `worker`. The setup
  script copies their TOML files into `~/.codex/agents/` so Codex can discover them as regular
  files. The Stow package excludes the base and the roles.

On Windows, the same portable base is installed at `%ProgramData%\OpenAI\Codex\config.toml` with
`setup/codex.ps1`; see `windows.md` for the Windows workflow. The writable user config remains
`%USERPROFILE%\.codex\config.toml`.

Preview a clean setup, then apply it:

```bash
./setup/codex.sh --dry-run
./setup/codex.sh
```

The apply step may ask for `sudo` when `/etc/codex/config.toml` needs to be installed or updated. It
creates `~/.codex` as a real directory and uses Stow's `--no-folding` option so that the directory
itself does not become a repository symlink.

After editing a role in the repository, rerun the setup script and start a new Codex session. The
installer updates only role files carrying the repository's managed marker. A conflicting file or
symbolic link at a managed role path stops setup.

Keep machine-local settings in `~/.codex/config.toml`. That file is intentionally not tracked,
linked, created, read, or modified by the setup script. Examples of machine-local settings include
trusted projects, absolute workspace paths, and notices written by Codex.

Codex merges configuration in this order, from highest to lowest precedence:

1. Command-line options
2. Project configuration
3. A named profile selected with `--profile`
4. `~/.codex/config.toml`
5. `/etc/codex/config.toml`
6. Built-in defaults

Zed remains configured through its registry-managed `codex-acp` settings.

The script is for clean setup, not migration. It stops instead of replacing an existing `~/.codex`
symlink, an unrelated `/etc/codex/config.toml`, or conflicting Stow targets. Resolve those
conditions manually before running it again.

## Set Up on a New Computer

After Homebrew setup, add its bin directory to the current shell so the Stow preview can find the
newly installed command. Use the executable printed in the setup's `Using Homebrew:` message as
`brew_bin`. The example uses the standard Linux path. On Apple Silicon macOS, use
`/opt/homebrew/bin/brew`.

<!-- dprint-ignore -->
```bash
git clone https://github.com/acidx27x/dotfiles.git ~/dotfiles
cd ~/dotfiles

./setup/homebrew.sh
brew_bin=/home/linuxbrew/.linuxbrew/bin/brew
brew_prefix=$("$brew_bin" --prefix)
export PATH="$brew_prefix/bin:$PATH"

./setup/rust.sh
python3 setup/zed-settings.py sync

./setup/stow.sh deploy --dry-run
./setup/stow.sh deploy
```

Each successful bootstrap script prints a terminal-restart reminder. On a new computer, finish the
Stow commands first, then close the current terminal and open a new one once.

## Regression Tests

Run the isolated suite with GNU Stow, Perl, and ripgrep installed:

```bash
TMPDIR=/tmp ./setup/tests/stow.Tests.sh
```

The suite uses a disposable home and repository path containing spaces. It covers malformed
selections, additive and repeated deployment, profiles and duplicate package names, selective
removal, stale-link cleanup after source directory changes, shared-directory isolation, destination
restoration, folded-directory conversion, replacement, remove-all, ignore rules, conflicts, unsafe
user `.stowrc` options, dry-run snapshots, a local Neovim override, and retry after partial
application.

The suite mocks platform detection to test both default-profile branches consistently on the current
host. This does not verify native behavior on another platform or Bash version. Syntax checks can
also be run separately:

```bash
bash -n ./setup/stow.sh
bash -n ./setup/tests/stow.Tests.sh
```
