# Windows Setup

Windows uses Scoop for packages and Dotter for symbolic-link deployment. The `windows/` directory
contains their tracked configuration and is not a GNU Stow package.

## Bootstrap Scoop

Run the bootstrap from a non-elevated Windows PowerShell 5.1 session. PowerShell 7 is included in
the package list, so it is not required for the first run.

Choose one parent directory for all Scoop-managed data:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\setup\scoop.ps1 -Root 'D:\Scoop'
```

The selected parent is split into three directories:

| Purpose                                            | Example path      |
| -------------------------------------------------- | ----------------- |
| Scoop, user apps, shims, persistence, and modules  | `D:\Scoop\User`   |
| Apps installed later with `scoop install --global` | `D:\Scoop\Global` |
| Download cache                                     | `D:\Scoop\Cache`  |

To use Scoop's standard locations instead, omit `-Root`:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\setup\scoop.ps1
```

The script prints `%USERPROFILE%\scoop`, `%ProgramData%\scoop`, and `%USERPROFILE%\scoop\cache`,
then requires an explicit `y` or `yes`. Any other answer stops the setup. A non-interactive first
run must supply `-Root`.

Preview the selected paths and operations without downloading or changing anything:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\setup\scoop.ps1 `
  -Root 'D:\Scoop' -WhatIf
```

The bootstrap does not migrate Scoop. When Scoop already exists, omit `-Root` to keep its current
paths or pass the same parent again. A different requested path stops with an error.

After setup completes, close the current terminal and open a new one so that every process sees the
updated environment.

After importing the package list, the bootstrap uses the installed PowerShell 7 to install
PSScriptAnalyzer 1.25.0 for the current user from PowerShell Gallery when version 1.25.0 or newer is
not already available. The module is required by dprint's PowerShell formatter. This step is
included in `setup\scoop.ps1` and is skipped with `-WhatIf`. If package import fails, the bootstrap
still attempts module setup, then reports the original import error. Packages after the failed
package may remain uninstalled.

After successful package and module setup, the bootstrap creates a `tig` shim pointing to
`apps\git\current\usr\bin\tig.exe` under the Scoop user root. This exposes Git's bundled Tig to
PowerShell and LazyGit's custom commands. The `current` path follows Git upgrades.

## Package Bundle

`windows\scoop\Scoopfile.jsonc` is the Windows equivalent of the repository's Brewfile. It records
buckets and desired packages. The bootstrap removes comment lines before importing it:

```powershell
.\setup\scoop.ps1
```

Add or remove entries in the `apps` array to change the desired package list. Keep `Name`, `Source`,
and `Info` on each entry. WezTerm comes from the `versions` bucket as `wezterm-nightly`, and
`update_nightly` keeps nightly packages eligible for normal updates.

Easy Conflict (`ec`) uses a [local manifest](windows/scoop/manifests/ec.json) with a pinned release
and SHA-256 hashes for Windows x64 and Arm64. The bootstrap resolves `manifests/*.json` app sources
relative to the Scoopfile. To install only `ec`, run
`scoop install .\windows\scoop\manifests\ec.json` from the repository root.

The Scoop bundle includes both `extras/windows-terminal` (stable) and
`versions/windows-terminal-preview`. Preview 1.26 supports Windows Notification Center toasts for
terminal bells; the stable 1.25 config uses silent taskbar flashing. Scoop uses portable mode and
preserves each edition's settings across upgrades. Install either package with `scoop install` or
update it with `scoop update` followed by its package name. These portable editions cannot register
as Windows' default terminal application; use Store/MSIX Terminal for that capability.

To inspect the packages installed on a machine without overwriting the tracked list, export to a
temporary file and compare it manually:

```powershell
$generated = Join-Path $env:TEMP 'Scoopfile.generated.json'
scoop export --config | Set-Content -Encoding utf8 $generated
git diff --no-index .\windows\scoop\Scoopfile.jsonc $generated
```

The generated export contains installed versions and update metadata. Treat it as a snapshot for
review, not as a direct replacement for the versionless tracked list.

### 7-Zip

After package import and module setup succeed, `setup\scoop.ps1` imports
`apps\7zip\current\install-context.reg` from the Scoop user root. This registers 7-Zip's native
Explorer menu and drag-and-drop handlers for the current user. Each run enables the cascading 7-Zip
submenu and its icons. If registration fails, setup stops before replacing the existing Nilesoft
menu.

### Nilesoft Shell

Setup deploys [shell.nss](windows/nilesoft-shell/shell.nss) to
`apps\nilesoft-shell\current\shell.nss` under the Scoop user root. It expands `{{SCOOP}}` in the
terminal paths and writes in place to preserve Scoop's hard link. The first overwrite saves the
previous file as `persist\nilesoft-shell\shell.nss.bak`.

After a fresh install, finish the non-elevated bootstrap and check that `shell.nss` exists at the
path printed by setup. Open a new PowerShell window **as administrator** and
[register Nilesoft Shell once](https://nilesoft.org/docs/installation#scoop). This restarts Windows
Explorer, so finish any file transfers first.

```powershell
shell -register -restart
```

The Terminal submenu keeps Command Prompt and Windows PowerShell. It adds PowerShell 7, WezTerm,
Windows Terminal, Windows Terminal Preview and Git Bash when their Scoop executables exist. The
packaged Windows Terminal remains a fallback. Hold Shift when choosing a launcher to run it as
administrator. Skip the optional Scoop context menu registry imports for these launchers.

For later changes, edit the repository file and rerun `setup\scoop.ps1` without elevation. Setup
overwrites local edits and Dotter leaves this file alone.
[Ctrl+right-click the desktop](https://www.nilesoft.org/docs/get-started) to reload the menu.

## Deploy Dotfiles

[Dotter](https://github.com/SuperCuber/dotter) provides the Windows equivalent of this repository's
GNU Stow workflow. PowerShell 7 and Dotter 0.13.5 or newer are required. The wrapper resolves the
repository from its own location, so commands work outside the repository and when its path contains
spaces.

`windows/dotter/global.toml` defines package names and target paths. The default profile,
`windows/dotter/profiles/all.toml`, selects all mapped packages. The `minimal` profile selects Git,
Neovim, PowerShell, and Starship.

The `windows-terminal` package maps `windows/terminal/settings.json` to
`%SCOOP%\persist\windows-terminal\settings\settings.json`. The `windows-terminal-preview` package
maps `windows/terminal/settings.preview.json` to
`%SCOOP%\persist\windows-terminal-preview\settings\settings.json`. Both packages are in `all`; use
`-Package windows-terminal` or `-Package windows-terminal-preview` to select one independently.
Install the corresponding Scoop package first. Even with `-NoProfile`, the Dotter wrapper uses
`SCOOP` if set, then `root_path` from Scoop's configuration, then `%USERPROFILE%\scoop`. Preview and
deployment use the same path and preserve the caller's `SCOOP` value.

See [the migration notes](windows/terminal/README.md) for shortcuts, compatibility, performance, and
backing up the existing settings before the first deployment.

Dotter links the mapped Neovim files, including `nvim-pack-lock.json`, under `%LOCALAPPDATA%\nvim`.
Put machine-specific executables in `%LOCALAPPDATA%\nvim\lua\local_paths.lua`. The target `lua`
directory is real and the override is excluded from the mappings. If an older deployment linked the
override from the repository, save its contents before restowing `nvim`, then place the saved file
in the target.

### Typical Workflow

Use a Git clone or extract the repository archive if Git is unavailable. Run the Scoop bootstrap
from the repository root.

Close that terminal when the bootstrap prompts you, open PowerShell 7, and preview the default
Windows profile before deploying it. Generate the active Zed settings from the same checkout.

```powershell
python .\setup\zed-settings.py sync
pwsh -NoProfile -File .\setup\dotter.ps1 -WhatIf
pwsh -NoProfile -File .\setup\dotter.ps1
```

The plain command selects the `all` profile. Normal deploys add to the active selection without
removing unrelated packages:

```powershell
pwsh -NoProfile -File .\setup\dotter.ps1 -Action Deploy -Package nvim
pwsh -NoProfile -File .\setup\dotter.ps1 -Action Deploy -Package 'git,nvim'
pwsh -NoProfile -File .\setup\dotter.ps1 -Action Deploy -Profile minimal
```

Selective removal and refresh preserve every unrelated active package:

```powershell
pwsh -NoProfile -File .\setup\dotter.ps1 -Action Undeploy -Package nvim
pwsh -NoProfile -File .\setup\dotter.ps1 -Action Restow -Package nvim
```

Complete replacement and removal must be explicit:

```powershell
pwsh -NoProfile -File .\setup\dotter.ps1 -Action Deploy -Profile minimal -Replace
pwsh -NoProfile -File .\setup\dotter.ps1 -Action Undeploy -All
```

`-Package` accepts comma-separated names and removes duplicates. Empty values and missing names
around commas are rejected. `-Package` and `-Profile` are mutually exclusive. Undeploy and restow
require an explicit package or profile; only `-Action Undeploy -All` removes the complete managed
selection. Add `-WhatIf` to any command for a read-only preview.

Run `pwsh -NoProfile -File .\setup\dotter.ps1 --help` for the complete option summary. Help exits
before checking Dotter, environment variables, or machine state.

Edits to linked configuration files take effect immediately. Rerun `Restow` when mappings or the
selected package contents change. Repeated deployments are idempotent.

If a deployed link or its target directory was manually deleted, both `Deploy` and `Restow` recreate
the missing links from the repository with their original sources:

```powershell
pwsh -NoProfile -File .\setup\dotter.ps1 -Action Restow -Package codex -WhatIf
pwsh -NoProfile -File .\setup\dotter.ps1 -Action Restow -Package codex
```

Move unmanaged files or different symlinks out of the way and retry. Undeploy also succeeds if a
cached link has already been deleted.

### Retire a Package

Undeploy the package on each machine before removing its mapping from `windows/dotter/global.toml`
and its name from the profiles. Substitute the package name for `old`.

```powershell
pwsh -NoProfile -File .\setup\dotter.ps1 -Action Undeploy -Package old -WhatIf
pwsh -NoProfile -File .\setup\dotter.ps1 -Action Undeploy -Package old
```

If the mapping is already gone, the same commands can remove links recorded for that active package
in the verified cache. Unrelated deployments leave those links alone. A retired name cannot be
deployed or restowed.

If a retired package has no cached links, for example because it was empty, the wrapper stops before
making changes. Restore its previous mapping and run the selective undeploy before removing the
mapping again. If the cache fingerprint differs, recover the matching state and cache together
first.

### Active State and Reconciliation

The wrapper sends only the affected packages' cache entries to Dotter. Undeploy removes their cached
links even if their source or destination changed. `-Replace` also scopes in the packages being
removed, and `-All` includes all active packages.

Machine-local data is stored under `%LOCALAPPDATA%\dotfiles\dotter`:

| Path                      | Purpose                                                           |
| ------------------------- | ----------------------------------------------------------------- |
| `active-packages.json`    | Versioned package selection, Bat ownership, and cache fingerprint |
| `cache.toml` and `cache\` | Shared Dotter cache and generated data                            |

The wrapper fingerprints the cache file and recursively stored cache data after each successful
operation. A later run stops if the cache no longer matches the saved fingerprint. A named mutex
also prevents two wrapper processes from reconciling the same machine state concurrently.

Each real operation runs Dotter's dry-run before applying changes and again afterward. The wrapper
merges the temporary cache back and saves state only when the second preview reports no remaining
work. Failed previews, deployments, and convergence checks leave the shared cache and active state
unchanged. If saving state fails, the wrapper restores the previous cache and any environment value
it changed. An interrupted operation can leave some requested links changed; retry the same command
after resolving the failure. A process termination during the cache/state commit still requires
restoring matching cache and state if the fingerprint check fails. `-WhatIf` does not create
persistent state, links, cache data, or environment variables. Existing version 2 state needs no
migration.

Scoped deployment supports this repository's symbolic mappings with sources under each package's own
directory. It rejects templates, dependencies, and other unsupported mapping forms instead of
expanding an operation beyond its requested packages. Default Dotter hooks are disabled.

Use the wrapper to change the package selection. Applications that rewrite a linked file can change
the repository source. Review those changes with `git diff`.

### Symlink Prerequisite

Run deployment from a non-elevated PowerShell session with Windows Developer Mode enabled, or with
equivalent permission to create symbolic links. A deploy preview rejects Dotter's copy fallback if
symlink permission is unavailable. Before applying Deploy or Restow, a real operation also tests
both file and directory symlink capability. Failures retain the original Windows exception as the
inner error for diagnosis. Undeploy uses cached links and needs no symlink creation permission. The
wrapper never falls back to copying.

### bat Configuration

Scoop sets `BAT_CONFIG_DIR` to its package directory and persists `bat`'s default configuration with
a hard link. When `bat` is selected and successfully deployed, the wrapper sets the user-scoped
`BAT_CONFIG_PATH` to `%APPDATA%\bat\config` if it is unset. It refuses to replace a different
existing value.

Removing `bat` removes `BAT_CONFIG_PATH` only when the wrapper recorded ownership and the value is
still the managed path. Selecting or removing unrelated packages never changes it.

Close the terminal and open a new one after deployment or undeployment so the environment change is
visible to new processes.

### PowerShell Shell Integration

See the [PowerShell profile guide](powershell/README.md) for startup order, local overrides, and
picker bindings. The shared Starship configuration uses Git for Windows' `sh.exe` for its custom Git
provider and worktree modules. For a machine-local Git identity, use a conditional or untracked Git
include.

### Regression Tests

Run the isolated Windows suite after changing the wrapper or Dotter mappings:

```powershell
pwsh -NoProfile -File .\setup\tests\dotter.Tests.ps1
```

The suite uses unique temporary targets and a disposable repository whose paths contain spaces. It
covers malformed selections and profiles, dry-run immutability, package isolation with unrelated
pending changes, restoring deleted links and target directories, missing-source removal, restow,
replacement, conflict rejection, deployment and convergence failures, state-save rollback and retry,
cache fingerprinting, state validation, execution locking, orphaned-cache rejection, and explicit
remove-all. Bat ownership, conflicts, and environment rollback use a fake user environment store;
real Dotter operations still run against temporary links. The suite does not change the normal
Dotter state or user `BAT_CONFIG_PATH`.

For release validation, also run the default profile preview in a non-Developer-Mode session,
exercise Bat deployment/removal on a disposable Windows user, and test a real clone whose repository
path contains spaces.

## Location Limits

The configured roots contain Scoop-managed application payloads, persistence, shims, cache, and
PowerShell modules. Windows integrations can still use Windows-owned locations. In particular,
`FiraCode-NF` copies fonts into `%LOCALAPPDATA%\Microsoft\Windows\Fonts` and registers them for the
current user. Applications may also create Start Menu shortcuts or registry entries outside the
Scoop roots.

The bundle installs user-scoped packages. The global root is prepared for future elevated
`scoop install --global` commands but the bootstrap does not install anything globally.

## Codex Configuration Layers

Codex on Windows reads machine-wide defaults from `%ProgramData%\OpenAI\Codex\config.toml` before
the writable user config at `%USERPROFILE%\.codex\config.toml`. Install the repository's portable
base and global subagent roles from an elevated PowerShell 7 session:

```powershell
pwsh -NoProfile -File .\setup\codex.ps1 -WhatIf
pwsh -NoProfile -File .\setup\codex.ps1
```

The script installs `codex/config.toml` into the machine-wide location and copies the global roles
`explorer`, `reviewer`, and `worker` from `codex/.codex/agents/` into
`%USERPROFILE%\.codex\agents\`. Codex discovers the regular role files when a session starts. Dotter
continues to deploy the global `AGENTS.md`.

Rerun the setup script after editing the base or a role, then start a new Codex session. The script
updates only files carrying this repository's managed marker. A conflicting file or symbolic link at
a managed role path stops setup. The user config remains writable for trusted projects, model
migrations, notices, and other machine-local settings.

For Windows, the installer omits Unix absolute read paths but preserves the base config's
`":root" = "deny"` rule, workspace write access, explicit runtime and tool grants, and
sensitive-file deny rules. The config explicitly selects the MXC sandbox, which requires a
compatible, up-to-date Windows 11 installation. The legacy elevated sandbox requires root read
access, and the unelevated sandbox cannot enforce this profile. Do not switch to either or grant
broad reads to make setup work. Use Codex inside WSL2 if native MXC is unavailable.

Verify native compatibility from a project directory before starting a new session:

```powershell
codex -c windows.sandbox=mxc sandbox --include-managed-config `
  --permission-profile locked_folders_only -- cmd.exe /d /c echo MXC_OK
```

Expect `MXC_OK` and exit code 0. This checks startup, not isolation; also verify that a harmless
file outside the allowed paths cannot be read. Remove any legacy sandbox override in the user config
that conflicts with the installed MXC selection.

Normal users can read the installed file but cannot modify it under the default `ProgramData`
permissions. Run the script elevated again after changing the tracked base. Do not use
`%USERPROFILE%\.codex\managed_config.toml`; current Codex versions use the `ProgramData` config for
Windows defaults. `requirements.toml` in the same directory is reserved for enforced policy, not
portable defaults.
