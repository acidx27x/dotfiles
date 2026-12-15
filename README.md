# Dotfiles

Run these commands from the repository root. Deployment links configuration into your home. The
scripts under `setup/` install the applications separately.

## Linux and macOS

Install GNU Stow and Python 3. Generate the active Zed settings, then preview and deploy the profile
for your OS (`linux` or `macos`).

```sh
python3 setup/zed-settings.py sync
./setup/stow.sh deploy --dry-run
./setup/stow.sh deploy
```

For individual packages, use `./setup/stow.sh deploy --package git,nvim`. See the
[Stow guide](stow.md) for bootstrap, local overrides, conflict recovery and selective removal.
[Extra tools with mise](mise/README.md) covers Pokémon colorscripts and pyroclear.

## Windows

Run Scoop setup in a non-elevated Windows PowerShell 5.1 session. After setup, open PowerShell 7 and
preview the default Dotter profile before deploying it.

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\setup\scoop.ps1
```

```powershell
python .\setup\zed-settings.py sync
pwsh -NoProfile -File .\setup\dotter.ps1 -WhatIf
pwsh -NoProfile -File .\setup\dotter.ps1
```

See the [Windows guide](windows.md) for a custom Scoop root, symlink prerequisites, package
selection and recovery. See [Zed settings](zed.md) for keeping SSH and WSL connections local.

## Editor and Git workflows

For failed remote editor downloads, see [Zed](zed.md#recover-a-failed-remote-server-download)
and [VS Code](vscode.md).

See [Neovim setup and recovery](nvim/README.md) for the plugin lockfile and local tool paths, and
[Git and review tools](git/README.md) for editor selection, review shortcuts and merge recovery.

## Formatting

Use the repository's pinned dprint plugins. For example, run `dprint install` and
`dprint check bash`. PowerShell files also require PowerShell 7 and PSScriptAnalyzer 1.25.0 or newer
(`Install-PSResource PSScriptAnalyzer -Scope CurrentUser`). See the
[formatting instructions](.agents/skills/dotfiles-formatting/SKILL.md) for scope and exclusions.
