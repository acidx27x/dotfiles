# PowerShell 7

The `powershell` Dotter package manages the standard PowerShell 7 CurrentUserCurrentHost profile and
loads split configuration from `%USERPROFILE%\.config\powershell`. The
[Windows setup guide](../windows.md) covers Scoop and Dotter. Deploy the configuration with the
default profile or select it directly:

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

## Verify a Profile Change

Use PowerShell 7 with `-NoProfile` to load `profile.ps1` explicitly and check command resolution.
Use an interactive session to exercise PSReadLine and PSFzf bindings. Open a fresh terminal to
confirm that the standard CurrentUserCurrentHost profile loads the same configuration.
