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

## Example Repository Structure

Most top-level directories are Stow packages. Setup-only directories such as `setup/` are
exceptions.

```text
~/dotfiles/
├── git/
│   └── .gitconfig
├── zsh/
│   └── .zshrc
└── nvim/
    └── .config/
        └── nvim/
            └── init.lua
```

Files inside a package should use the same path they will have under your home directory.

For example:

```text
~/dotfiles/nvim/.config/nvim/init.lua
```

links to:

```text
~/.config/nvim/init.lua
```

## Deployment Wrapper

The wrapper detects Linux or macOS, resolves the repository from its own path, validates every
selection, targets `$HOME`, and passes `--no-folding` to Stow. It can be called from any working
directory, including when the repository path contains spaces.

Every operation first runs Stow with `--simulate`. If preflight reports a conflict, the apply step
does not run. `--dry-run` stops after the simulation and creates no links, state, or cache files.
The wrapper never passes `--adopt` or `--override`, and it isolates Stow from user `.stowrc` options
so those settings cannot weaken conflict handling.

The wrapper embeds a Perl adapter that uses the installed GNU Stow CLI and library. The adapter
scopes Stow's link planning to the selected packages, including dangling links in shared
directories. It uses the same planning rules for preflight and apply. A later filesystem failure
during apply can leave earlier changes in place; the wrapper reports failure but does not roll back
those changes.

### Deploy Packages

Deploy is additive: packages not named by the command remain linked.

```bash
./setup/stow.sh deploy --package nvim
./setup/stow.sh deploy --package git,nvim
./setup/stow.sh deploy --package git --package nvim
```

Add `--dry-run` to preview any command:

```bash
./setup/stow.sh deploy --package nvim --dry-run
```

### Keep Target Directories Real with `--no-folding`

By default, Stow may replace an entire target directory with one symlink to the package directory.
For example, it may make `~/.config/bash` a symlink to `~/dotfiles/bash/.config/bash`.

Use `--no-folding` when an application or local configuration needs to create untracked files beside
the linked files. Stow then keeps the target directories real and links their contents individually.
A `.gitignore` prevents files from being tracked, but does not prevent them from being created
inside the repository when their parent directory is a symlink.

The wrapper always enables `--no-folding`, including deploy, undeploy, restow, preflight, and
replacement operations. The direct Stow examples below are retained for migration and diagnosis.

The following packages need or benefit from `--no-folding`:

| Package     | Target directory      |
| ----------- | --------------------- |
| `codex`     | `~/.codex`            |
| `bash`      | `~/.config/bash`      |
| `zsh`       | `~/.config/zsh`       |
| `nvim`      | `~/.config/nvim`      |
| `zed`       | `~/.config/zed`       |
| `brew`      | `~/.config/homebrew`  |
| `mise`      | `~/.config/mise`      |
| `htop`      | `~/.config/htop`      |
| `atuin`     | `~/.atuin`            |
| `broot`     | `~/.config/broot`     |
| `worktrunk` | `~/.config/worktrunk` |

- `codex`: Codex writes machine-local config, authentication, packages, logs, and other state. Use
  `setup/codex.sh`, which creates the directory and passes `--no-folding`.
- `bash` and `zsh`: `conf.local.d/` and local shell files are intentionally untracked.
- `nvim`: `lua/core/paths_override.lua` is machine-local; the tracked `nvim-pack-lock.json` is
  deployed so removed plugins stay removed on other machines.
- `zed`: `settings.json` contains machine-local connections and agent server options. Generate it
  before Stow deploy so `--no-folding` links the file without linking the entire directory into the
  repository.
- `brew`: Homebrew writes `trust.json` and `trust.json.lock`. Its Stow-local ignore prevents
  generated copies already in the package from being linked back into the target directory.
- `mise`: Keep local overrides and generated lockfiles beside the linked config, outside the repo.
- `htop`: htop writes `htop_history`.
- `atuin`: Atuin keeps config, databases, keys, sessions, logs, and other state together.
- `broot`: Broot may create its own configuration and launcher files beside the managed config.
- `worktrunk`: Worktrunk writes `approvals.toml` beside its user config.

For example:

```bash
stow --no-folding --target="$HOME" bash zsh nvim zed brew mise htop atuin broot worktrunk
```

To convert packages that are already stowed with folded directory links, preview and then restow
them:

```bash
stow --restow --simulate --verbose --no-folding --target="$HOME" \
  bash zsh nvim zed brew mise htop atuin broot worktrunk
stow --restow --verbose --no-folding --target="$HOME" \
  bash zsh nvim zed brew mise htop atuin broot worktrunk
```

Inspect the package directories before converting them. Any generated or machine-local files that
were already created through a folded directory link are physically inside the repository and remain
package contents until moved back to the real target directory.

It is safe to use `--no-folding` for every package. Doing so creates more individual symlinks, but
gives applications no opportunity to place generated or machine-local files inside the repository
through a folded directory symlink.

### Deploy Profiles

```bash
./setup/stow.sh deploy --profile common
```

Profiles under `stow/profiles/` contain package names only. `common` is the portable selection;
`linux` and `macos` are the complete platform defaults. A plain deploy chooses the current
platform's default profile:

```bash
./setup/stow.sh deploy
```

Use either `--package` or `--profile`, not both. `--package` may be repeated and accepts
comma-separated names; `--profile` selects exactly one profile. Duplicate package names are removed
before Stow runs. Profile contents are validated exactly like command-line package names. Empty
names, including a trailing comma such as `--package nvim,`, are rejected.

### Remove or Refresh Packages

Undeploy removes only the selected package links and leaves unrelated packages in place. Complete
removal requires the explicit `--all` option. If a destination was replaced with a regular file or a
foreign symlink, undeploy preserves it and can still succeed. Deploy and restow report a conflict at
that destination.

```bash
./setup/stow.sh undeploy --package nvim
./setup/stow.sh undeploy --profile common
./setup/stow.sh undeploy --all
```

Restow removes and recreates only the selected package links. Use it after adding, moving, or
deleting files inside a package:

```bash
./setup/stow.sh restow --package nvim
```

Removal planning scans the target tree without following directory symlinks, so restow and undeploy
also remove old links beneath source subdirectories that were deleted or renamed. Directories that
deny access, such as macOS's protected `~/.Trash`, are skipped with a warning; links inside them
remain untouched. Other directory-reading errors still abort the operation. Only relative links into
the affected package at the corresponding source path are owned by the wrapper. Foreign links and
links belonging to unselected packages are preserved, including dangling ones. If deploy or restow
would need to replace or unfold an unselected package's link, preflight reports a conflict; select
that package too when its conversion is intended.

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

A selectable package must be an existing top-level directory and must not be one of the explicit
repository-only or platform exclusions: `.agents`, `.aws`, `.codex`, `.git`, `brave`, `setup`,
`windows`, or `wsl`. Unknown packages and profiles fail before Stow runs. Configuration packages
omitted from a default profile, such as `ssh`, remain available through `--package`.

Profile files accept one package name per line, plus blank lines and full-line comments:

```text
# Example profile
git
nvim
zsh
```

### Ignore Rules

The `stow` package deploys `stow/.stow-global-ignore` as `~/.stow-global-ignore`. It retains GNU
Stow's built-in exclusions for version-control metadata, package documentation, editor backups,
autosave files, and temporary lock files, and adds `.DS_Store`. Markdown helper files are excluded,
while the managed `codex/.codex/AGENTS.md` remains linked. It also excludes `stow/profiles/`, which
is wrapper metadata rather than home-directory configuration. Known machine-local files beside
managed configuration, including Neovim's `paths_override.lua`, are also excluded. The tracked
`nvim-pack-lock.json` is linked by the `nvim` package. The global ignore file also skips
`~/.local/share/containers`, which may contain unreadable Podman overlay directories during restow
or undeploy. The `brew` package repeats that exclusion in its local ignore file, which takes
precedence over the global one.

A package's `.stow-local-ignore` continues to take precedence for that package, as defined by GNU
Stow. The `codex` local rules explicitly exclude `.DS_Store` too. The `brew` and `wsl` local rules
also exclude Markdown helpers.

## Add Existing Dotfiles

Move existing configuration files into the appropriate package:

```bash
mkdir -p ~/dotfiles/zsh
mv ~/.zshrc ~/dotfiles/zsh/
```

Then create the symlink:

```bash
./setup/stow.sh deploy --package zsh
```

For an application stored under `~/.config`:

```bash
mkdir -p ~/dotfiles/nvim/.config
mv ~/.config/nvim ~/dotfiles/nvim/.config/
./setup/stow.sh deploy --package nvim
```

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

Run the Homebrew setup to install missing entries from the global Brewfile. It uses the official
installer to set up Homebrew and Stow's `--no-folding` option to link the `brew` package as needed.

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

The apply step may ask for `sudo` while the official Homebrew installer creates its platform-default
prefix.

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

<!-- dprint-ignore -->
```bash
git clone <repository-url> ~/dotfiles
cd ~/dotfiles

./setup/homebrew.sh
./setup/rust.sh

./setup/stow.sh deploy --dry-run
./setup/stow.sh deploy
```

Each successful bootstrap script prints a terminal-restart reminder. On a new computer, finish the
Stow commands first, then close the current terminal and open a new one once.

## Command Reference

| Command                                           | Purpose                             |
| ------------------------------------------------- | ----------------------------------- |
| `setup/stow.sh deploy --package <name>`           | Add one package                     |
| `setup/stow.sh deploy --package <a,b>`            | Add multiple packages               |
| `setup/stow.sh deploy --profile <name>`           | Add a profile                       |
| `setup/stow.sh undeploy --package <name>`         | Remove one package                  |
| `setup/stow.sh restow --package <name>`           | Refresh one package                 |
| `setup/stow.sh deploy --profile <name> --replace` | Replace the complete selection      |
| `setup/stow.sh undeploy --all`                    | Remove all recognized package links |
| `<command> --dry-run`                             | Preview without applying changes    |

## Regression Tests

Run the isolated suite with GNU Stow, Perl, and ripgrep installed:

```bash
./setup/tests/stow.Tests.sh
```

The suite uses a disposable home and repository path containing spaces. It covers malformed
selections, additive and repeated deployment, profiles and duplicate package names, selective
removal, stale-link cleanup after source directory changes, shared-directory isolation, destination
restoration, folded-directory conversion, replacement, remove-all, ignore rules, conflicts, unsafe
user `.stowrc` options, dry-run snapshots, and engine failures including partial application.

The suite mocks platform detection to test both default-profile branches consistently on the current
host. This does not verify native behavior on another platform or Bash version. Syntax checks can
also be run separately:

```bash
bash -n ./setup/stow.sh ./setup/tests/stow.Tests.sh
```
