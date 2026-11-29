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

## Deploy Dotfiles

[Dotter](https://github.com/SuperCuber/dotter) provides the Windows equivalent of this repository's
GNU Stow workflow. PowerShell 7 and Dotter 0.13.5 or newer are required. The wrapper resolves the
repository from its own location, so commands work outside the repository and when its path contains
spaces.

`windows\dotter\global.toml` is the only source of file-to-target mappings: Markdown helper files
are omitted from these mappings; `codex/.codex/AGENTS.md` is intentionally mapped as configuration.

| Package      | Destination                                                                 |
| ------------ | --------------------------------------------------------------------------- |
| `git`        | `%USERPROFILE%\.gitconfig`                                                  |
| `ssh`        | `%USERPROFILE%\.ssh\config` and `.ssh\config.d\linux.conf`                  |
| `nvim`       | `%LOCALAPPDATA%\nvim`                                                       |
| `wezterm`    | `%USERPROFILE%\.config\wezterm`                                             |
| `atuin`      | `%USERPROFILE%\.atuin`                                                      |
| `starship`   | `%USERPROFILE%\.config\starship.toml`                                       |
| `bat`        | `%APPDATA%\bat\config`                                                      |
| `broot`      | `%APPDATA%\dystroy\broot\config` (`conf.hjson`, `skins\iceberg-dark.hjson`) |
| `lazygit`    | `%LOCALAPPDATA%\lazygit\config.yml`                                         |
| `tuicr`      | `%APPDATA%\tuicr\config.toml` and `themes`                                  |
| `ec`         | `%APPDATA%\ec\themes.json`                                                  |
| `zellij`     | `%APPDATA%\Zellij\config\config.kdl` and `config\layouts`                   |
| `powershell` | `%USERPROFILE%\Documents\PowerShell\Microsoft.PowerShell_profile.ps1`       |

`windows\dotter\profiles\all.toml` is the default tracked profile. The optional `minimal` profile
contains `git`, `nvim`, `powershell`, and `starship`. Profiles contain package names only and are
validated against `global.toml` before Dotter runs.

The `windows-terminal` package maps `windows/terminal/settings.json` to
`%SCOOP%\persist\windows-terminal\settings\settings.json`. The `windows-terminal-preview` package
maps `windows/terminal/settings.preview.json` to
`%SCOOP%\persist\windows-terminal-preview\settings\settings.json`. Both packages are in `all`; use
`-Package windows-terminal` or `-Package windows-terminal-preview` to select one independently.
Install the corresponding Scoop package first. The PowerShell profile initializes `SCOOP` from the
installed Scoop command when it is unset, preserving any existing value. Reopen PowerShell after
deploying the profile to load it. See [the migration notes](windows/terminal/README.md) for
shortcuts, compatibility, performance, and backing up the existing settings before the first
deployment.

Dotter recursively expands the current Neovim directory mapping into file symlinks. Generated files
such as `%LOCALAPPDATA%\nvim\nvim-pack-lock.json` and
`%LOCALAPPDATA%\nvim\lua\core\paths_override.lua` therefore remain outside the repository. Their
existing repository `.gitignore` entries remain as additional protection.

### Typical Workflow

Place the repository on the machine first. Clone it when Git is already available, or download and
extract the repository archive when bootstrapping a machine without Git. Then open a non-elevated
PowerShell session in its root and bootstrap Scoop:

```powershell
git clone git@github.com:acidx27x/dotfiles.git $HOME\dotfiles
Set-Location $HOME\dotfiles
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\setup\scoop.ps1 `
  -Root 'D:\Scoop'
```

Close that terminal when the bootstrap prompts you, open PowerShell 7, and preview the default
Windows profile before deploying it:

```powershell
pwsh -NoProfile -File .\setup\dotter.ps1 -WhatIf
pwsh -NoProfile -File .\setup\dotter.ps1
```

The plain command selects the `all` profile. Normal deploys add to the active selection without
removing unrelated packages:

```powershell
pwsh -NoProfile -File .\setup\dotter.ps1 -Action Deploy -Package nvim
pwsh -NoProfile -File .\setup\dotter.ps1 -Action Deploy -Package git,nvim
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
the missing links from the repository without a force option:

```powershell
pwsh -NoProfile -File .\setup\dotter.ps1 -Action Restow -Package codex -WhatIf
pwsh -NoProfile -File .\setup\dotter.ps1 -Action Restow -Package codex
```

The source files must still exist. If a real file or a different symlink occupies a destination, the
operation stops without overwriting it; move that conflicting item aside and retry. Undeploy also
succeeds when a cached link has already been deleted.

### Active State and Reconciliation

The wrapper keeps one shared cache, but each operation gives Dotter a temporary cache containing
only the requested packages. Deploy and Restow refresh those packages; Undeploy removes their cached
links, including links whose sources or configured destinations have changed. Unrelated packages
keep their existing links and cache entries, even when they have pending changes. `-Replace` also
includes packages being removed, and `-All` includes every active package. The preview lists the
packages the operation can change.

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

Do not edit the machine-local files to select packages; use the wrapper. They are deliberately
outside Git and must not be committed.

Edits to an already linked configuration file take effect through the symlink, so changing only its
contents does not require another deployment. Review those edits with `git diff` and commit them
from the repository as usual.

### Symlink Prerequisite

Run deployment from a non-elevated PowerShell session with Windows Developer Mode enabled, or with
equivalent permission to create symbolic links. A deploy preview rejects Dotter's copy fallback if
symlink permission is unavailable. Before applying Deploy or Restow, a real operation also tests
both file and directory symlink capability. Failures retain the original Windows exception as the
inner error for diagnosis. Undeploy uses cached links and needs no symlink creation permission. The
wrapper never falls back to copying.

After the Scoop bootstrap has completed, close that terminal and open PowerShell 7 so `dotter` and
`pwsh` are on `PATH`. Preview the complete deployment first:

```powershell
pwsh -NoProfile -File .\setup\dotter.ps1 -WhatIf
```

Deploy after resolving any reported conflicts:

```powershell
pwsh -NoProfile -File .\setup\dotter.ps1
```

An existing unmanaged file, changed managed target, or unexpected symlink stops reconciliation. Back
up or move the conflict manually. The wrapper does not expose Dotter's destructive `--force`
behavior and never adopts unrelated files.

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

The `powershell` Dotter package manages the standard PowerShell 7 CurrentUserCurrentHost profile and
loads split configuration from `%USERPROFILE%\.config\powershell`. Deploy it with the default
profile or select it directly:

```powershell
pwsh -NoProfile -File .\setup\dotter.ps1 -Action Deploy -Package powershell
```

The profile initializes Scoop tools when available: Atuin, bat, Broot, eza, fzf, Starship, zoxide,
and direnv. PSFzf adds Ctrl+T file selection and Alt+C directory selection; Atuin keeps Ctrl+R
history search. Tab uses PSFzf to select PowerShell completions when available, with a native
PSReadLine menu as fallback. Inside the PSFzf completion list, Ctrl+N/P move down/up and Ctrl+B/F
move left/right within the filter text; Tab/Shift+Tab move down/up and Enter accepts a candidate.
Escape cancels. Outside the picker, existing editing keys retain their behavior. The Scoopfile
installs PSFzf from Extras. Use Ctrl+X Ctrl+F to run `Find-FzfPath` (`ffd`) for file and directory
actions, or Ctrl+X Ctrl+G to run `Find-FzfContent` (`frg`) for interactive ripgrep search and
actions. `Find-FzfPath` uses Ctrl+S to switch between files and directories. Local overrides can be
placed in `%USERPROFILE%\.config\powershell\conf.local.d`.

Use `Get-CurrentShell` to print the shell version and `Get-ShellFunction` to list available
functions. Helpers use PowerShell Verb-Noun names; short commands such as `lg`, `hl`, `bathelp`,
`br`, and the eza listing commands remain available as aliases.

Personal aliases are declared in `profile.ps1`; tool-specific aliases stay in `conf.d`. Interactive
startup loads `colors.ps1` before tool setup and machine-local overrides, matching the Bash and Zsh
color modules. It lists the theme locations and initializes optional vivid with `iceberg-dark`,
preserving an existing `LS_COLORS`. Set `$env:VIVID_THEME` before loading the profile to select
another theme. `NO_COLOR` or `TERM=dumb` skips this module.

The color module also defines Iceberg syntax, suggestion, and selection colors for PSReadLine,
matching Bash's ble.sh palette, and adds `-R` to `LESS` without discarding existing options. The
`rg` alias applies Bash's ripgrep palette (cyan paths, green line/column numbers, bold red matches),
preserving argument order and pipeline input. Explicit command options come last and can override
the defaults. `NO_COLOR` and `TERM=dumb` bypass these color defaults. Use `Get-ColorStatus` to
inspect color variables and command resolution, including when colors are disabled.

[vivid supports Windows](https://github.com/sharkdp/vivid/releases) and generates `LS_COLORS` for
tools such as fd. Native `Get-ChildItem` uses
[`$PSStyle.FileInfo`](https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.core/about/about_ansi_terminals)
instead; vivid does not theme PSReadLine, bat, fzf, or the terminal palette.

Atuin records new commands after the profile is loaded. To import existing PowerShell history once,
run:

```powershell
atuin import powershell
```

Native proxy helpers update the current process environment, inherited by child processes, and
refresh .NET's default proxy for new HTTP clients in the current PowerShell session:

```powershell
Enable-Proxy -HttpProxy 'http://127.0.0.1:7890' -HttpsProxy 'http://127.0.0.1:7890' `
  -SocksProxy 'socks5h://127.0.0.1:7891' -BypassList 'localhost,127.0.0.1,::1'
Enable-Proxy -HttpsProxy 'http://proxy.example:8080' # Removes HTTP/SOCKS; preserves bypasses.
Enable-KaringProxy # Native Karing on port 3067; preserves bypasses.
Get-Proxy # Displays eight variables with URL credentials redacted.
Disable-Proxy # Removes endpoints; preserves bypasses.
```

`Invoke-RestMethod` and `Invoke-WebRequest` use this .NET default unless overridden by `-Proxy`,
`-NoProxy`, or existing web-session settings. No `$PSDefaultParameterValues` entries are added.
Existing HTTP clients and reused web sessions may retain their previous proxy configuration. Disable
selects direct connections for new .NET clients, without changing Windows proxy settings. The .NET
bypass list supports exact hostnames/IP addresses and leading-dot domain suffixes; leading-dot
entries match the domain itself and its subdomains. SOCKS uses `socks5` internally for .NET, while
the environment keeps the supplied `socks5h` URL. Invalid endpoint strings remain in the environment
and are parsed only when a .NET request uses them.

Enable replaces all endpoints; omitted protocols are removed. Omitting `-BypassList` preserves
existing bypass values; supplying it replaces both variants. `-BypassList ''` clears bypasses:
PowerShell 7.0–7.4 removes the variables, while 7.5+ retains empty values. See Microsoft's
[environment-variable documentation](https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.core/about/about_environment_variables).
On Windows, uppercase and lowercase names refer to the same variable, so paired status entries show
the same value. Case-sensitive platforms keep them separate. Status uses `<unset>` for missing
variables and a blank value for empty variables.

The first pass includes basic aliases and shared tool integrations. Follow-up candidates for
PowerShell parity include Git pickers, encoding conversion helpers, and Zone.Identifier cleanup. WSL
and Unix-specific helpers should only be ported when they have a native Windows use.

The shared Starship configuration uses `sh` for its custom Git provider and worktree modules on Unix
and Git for Windows' `sh.exe` on Windows. No separate generated Starship configuration is required.

The deployed files are symbolic links, not filesystem read-only files. If an application rewrites a
linked configuration file, it changes the repository source and will appear in `git diff`.

The tracked Git configuration behavior is unchanged. For machine-local identity, use Git's normal
conditional includes or a separate untracked include file rather than editing deployment state.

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

For Windows, the installer omits Unix absolute read paths and adds `":root" = "read"` to the
filesystem profile because the elevated sandbox requires broad read access. Workspace write limits
and explicit deny rules still apply. The sensitive-file deny globs cover workspace roots; files
outside those roots may be readable, including credentials and private documents. Linux and macOS
retain the base config's restricted read access.

Normal users can read the installed file but cannot modify it under the default `ProgramData`
permissions. Run the script elevated again after changing the tracked base. Do not use
`%USERPROFILE%\.codex\managed_config.toml`; current Codex versions use the `ProgramData` config for
Windows defaults. `requirements.toml` in the same directory is reserved for enforced policy, not
portable defaults.
