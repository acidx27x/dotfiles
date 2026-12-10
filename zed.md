# Shared Zed settings

`setup/zed-settings.py` generates the active `zed/.config/zed/settings.json` in each checkout. Git
ignores it. Keep SSH and WSL connections, `proxy`, and ACP `agent_servers` in its marked **LOCAL**
section. Commit shared preferences in [settings.shared.json](zed/.config/zed/settings.shared.json)
and see [Zed keymaps](zed/docs/keymaps.md) for shortcuts shared with Neovim.

## Set up or refresh

On Linux or macOS, sync before deploying the Zed package with Stow to `~/.config/zed`.

```bash
python3 setup/zed-settings.py sync
./setup/stow.sh deploy --package zed
```

On Windows, the [Scoopfile](windows/scoop/Scoopfile.jsonc) provides Python. Sync before deploying
Zed with Dotter to `%APPDATA%\Zed`.

```powershell
python .\setup\zed-settings.py sync
pwsh -NoProfile -File .\setup\dotter.ps1 -Package zed
```

Run `sync` again after pulling changes to `settings.shared.json`. It replaces only the SHARED
section and keeps the LOCAL section, including connections, proxy, and ACP settings saved by Zed.
Each machine needs its own checkout for its local file to stay separate.

`sync` seeds an empty `agent_servers` object in LOCAL if it is missing, so Zed can save ACP model,
reasoning, mode, and other per-agent choices there. Keep the entire object local. The separate
`agent` UI and tool preferences remain shared. If `agent_servers` already appears in SHARED, move it
to LOCAL before syncing.

## Recover a failed remote server download

Run the installer from the repository root on the remote Linux host or inside WSL, as the user Zed
connects as. Replace the example with the full stable version requested in your local Zed log,
including the build number and commit SHA.

```bash
./setup/zed-server.sh '0.217.3+stable.105.80433cb239e868271457ac376673a5f75bc4adb1'
```

The script uses `curl` and `gzip` to install the matching GitHub release into `~/.zed_server` on
x86_64 or ARM64. Reconnect from Zed after the install finishes.

If GitHub is unreachable from the remote host, try setting `"upload_binary_over_ssh": true` on that
connection in the LOCAL section on your client. Zed will download the server locally and upload it
over SSH. See [Zed's remote development guide](https://zed.dev/docs/remote-development).

## Project overrides

Put project-specific settings in that project's `.zed/settings.json`. Global search excludes
Git-ignored files by default; add only the ignored paths needed in a project:

```jsonc
{
  "file_scan_inclusions": ["generated/schemas/**", "..."]
}
```

`"..."` appends to the inherited list instead of replacing it. The same applies to
`file_scan_exclusions`, which takes precedence over inclusions. To include all ignored files for one
project, set `search.include_ignored` to `true` and `file_finder.include_ignored` to `"all"` there;
these values override the shared defaults for that project.

## Promote a setting changed in Zed

Zed edits the active `settings.json`. If it changes a setting in the SHARED section, promote that
section into the tracked file, review the diff, and commit it:

```bash
python3 setup/zed-settings.py promote
git diff -- zed/.config/zed/settings.shared.json
git add zed/.config/zed/settings.shared.json
```

On Windows, use `python` instead of `python3`. If a new preference lands in the LOCAL section, move
its JSON entry to the SHARED section before promoting. Keep `ssh_connections`, `wsl_connections`,
`proxy`, and `agent_servers` in LOCAL. Zed can read SSH hosts from the machine's SSH config because
`read_ssh_config` is enabled in the shared settings.

If `promote` stops after updating `settings.shared.json`, rerun it. When the shared sections match,
the retry refreshes the active file's marker and preserves its LOCAL section. If `promote` reports a
conflict, reconcile the shared section in both files and rerun it. If `sync` reports an active
shared edit, run `promote` first.

Both commands require the section markers in an existing active file. When migrating from an
unmarked `settings.json`, back it up outside the checkout, run `sync`, and paste the machine-local
settings into LOCAL. Remove any machine-local entries from `settings.shared.json` before syncing.

## Verify changes

Run the standard-library tests in disposable fixtures from the repository root.

```bash
python3 -B -m unittest discover -s setup/tests -p 'zed_settings_test.py'
```

On a deployed machine, use Zed's settings editor to change a preference and confirm the edit reaches
the checkout's active file with both section markers intact.
