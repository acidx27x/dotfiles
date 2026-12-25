# Neovim

This package uses native `vim.pack`. The Brewfile selects Neovim HEAD and Scoop selects
`versions/neovim-nightly`. Neovim 0.12 runs the base configuration. Native multicursor mappings are
enabled on 0.13 and newer.

## Setup

From the repository root on Linux or macOS, preview the package and then deploy it.

```sh
./setup/stow.sh deploy --package nvim --dry-run
./setup/stow.sh deploy --package nvim
```

On Windows use PowerShell 7 after setting up Scoop and Dotter.

```powershell
pwsh -NoProfile -File .\setup\dotter.ps1 -Package nvim -WhatIf
pwsh -NoProfile -File .\setup\dotter.ps1 -Package nvim
```

If switching from stable, use `brew uninstall neovim` followed by `brew install --HEAD neovim`, or
`scoop uninstall neovim` followed by `scoop install versions/neovim-nightly` with the `versions`
bucket enabled. Check `nvim --version` after switching. See the [Stow guide](../stow.md) and
[Windows guide](../windows.md) for bootstrap and recovery.

Start Neovim to install missing locked packages. First install requires Git and network access.
Install `tree-sitter` CLI 0.26.1 or later, `curl`, `tar` and a C compiler usable by
`tree-sitter build` for parser installation. Install `fzf` for the pickers, `rg` for live grep and
project replacement, and `fd` for fast file listing. Run `:TSInstallConfigured` to install the
configured parsers after adding these tools. For the lockfile and loader details, see
[architecture](docs/architecture.md).

## Local tools

Create `lua/local_paths.lua` under `:echo stdpath('config')`. The enclosing `lua` directory stays
local to the machine. Return a table of executable paths, for example on Unix:

```lua
return {
  clangd = "/opt/llvm/bin/clangd",
  ["clang-format"] = "/opt/llvm/bin/clang-format",
}
```

The config checks the local override before its normal executable names. Supported feature keys
include `clangd`, `neocmake` (`neocmakelsp`), `ruff`, `ty`, `codelldb`, `ctags`, `rg`, `python`,
`clang-format` and `gersemi`. `rg` overrides project marker search and grug-far. For tools that
plugins resolve directly, use `PATH`. Use `:checkhealth` and `:ConformInfo` to see availability.

## Shortcuts and workflows

Space is the leader. Pause after a prefix for MiniClue hints. Use `<Space>pk` to search mappings and
`:verbose nmap {keys}` to identify a mapping in the active buffer. LSP and Gitsigns bindings can
appear after attachment.

| Keys                                   | Action                                                                                |
| -------------------------------------- | ------------------------------------------------------------------------------------- |
| `<Space>sv/sh/sf/st`                   | Vertical split, horizontal split, float/dock, move window to tab                      |
| `<Space>sH/sJ/sK/sL`                   | Move the split to the left/bottom/top/right edge                                      |
| `<Space>sx/s=`                         | Exchange splits or equalize sizes                                                     |
| `<Space>bd/bn/bp/bb`                   | Delete, next, previous or alternate buffer                                            |
| `<Space>tt/tv/th`                      | Terminal in a tab, vertical or horizontal split                                       |
| `<Space>tb/ty/tg`                      | Broot, Yazi, or Lazygit in a float                                                    |
| `<Space>ha/ht/hn/hp`, `<Space>h1`–`h4` | Add to Harpoon, open menu, cycle or jump to a slot                                    |
| `<Space>np/sn`                         | Center the layout or open the Snipe buffer menu                                       |
| `<Space>ed/et/el/eq`                   | Diagnostics on/off, current-line virtual text/lines, location list                    |
| `<Space>nd/nh`                         | Dismiss notifications or show their history                                           |
| `<Space>db/dB/dc/ds/dn/do/dR/dt`       | Debug breakpoint, conditional breakpoint, continue, step into/over/out, restart, REPL |
| `<Space>d?`                            | Evaluate under the cursor or a nonblank characterwise/linewise selection              |
| `<Space>fp/fd`                         | Copy the file path or directory                                                       |
| `<Space>cd/cD/cg`                      | Set window cwd, set tab cwd or inherit the global cwd                                 |
| `<Space>rc/vc/ns`                      | Edit init.lua, toggle cursor column or clear search highlighting                      |

`:Cwd`, `:Twd` and `:Lwd` show the global, tab and window directories. `:BTab {number}` (or `:btab`)
puts that buffer in a tab, including unnamed, modified and terminal buffers. In Harpoon's menu,
`Ctrl+s/h/t` opens the selection vertically, horizontally or in a tab.

### Search and file browsing

`<Space>pf` finds paths. `<Space>pF` includes ignored files. `<Space>pg` runs live grep and accepts
a nonblank single-line Visual selection. `<Space>pb/pd/ps/pr/ph` opens buffers, diagnostics, command
history, the previous picker or help. `<Space>p"` browses registers. After `<Space>pl`, press
`c/d/s/i/r/t/S` for LSP declarations, definitions, document symbols, implementations, references,
types or workspace symbols.

In file and grep pickers, `Alt+c` changes the search root for the current picker. Enter an absolute
path or a path relative to Neovim's working directory. Tab completes directory paths and Escape
returns to the same search. `Alt+i` toggles ignore rules while keeping `.git` excluded. `Ctrl+u/d`
scrolls the preview by half a page and `Ctrl+b/f` by a page. `Alt+o` switches the preview between
top and right. `Alt+l` wraps result rows and `Alt+w` wraps the preview. `Alt+/`, `Alt+z` and `Alt+p`
open help, toggle fullscreen and toggle the preview.

`<Space>pp` searches saved files in the window cwd for standalone uppercase TODO, FIXME, ERROR,
HACK, WARN, NOTE, HINT and INFO markers. It includes hidden paths, respects ignore rules and
excludes `.git`. `<Space>S` toggles grug-far, searches case-insensitively from the invocation's cwd
and prefills the selection in Visual mode. Review the diff before invoking Replace.

`<Space>of/ot/ov/os` opens cwd in Oil in a float, tab, vertical split or horizontal split. Uppercase
suffixes start at the current file's directory. `<Space>oh` aliases `<Space>os`. `<Space>mf` opens
MiniFiles. Inside either explorer, `g~` sets tab cwd and `g` followed by backtick sets
editing-window cwd. In MiniFiles this uses the focused directory column. In Oil, a bare backtick
sets the global cwd, and `<Space>fd/fp` copies the directory or entry path. In the file picker,
`Ctrl+o` reveals the selected file in Oil. Oil's `gf` searches recursively from its displayed
directory, restoring a floating explorer and cursor on cancellation.

`<Space>tb` and `<Space>ty` start Broot and Yazi in the active file's directory or the current
working directory. Broot starts ready to filter. Enter opens a file or search match in the launching
window, or browses a directory. Press Escape to leave input mode, then keep pressing Escape to back
out and quit, or type `:q` and press Enter to quit directly. Confirm a Yazi selection to open its
first file in the launching window and any additional files in tabs. Both pickers close their floats
before opening files.

`<Space>tg` starts Lazygit in a float at the Git worktree root. Its file edit action uses Neovim's
RPC server to open the file in the launching window and hide the float. Press `<Space>tg` again to
resume the session, or press `q` inside Lazygit to quit. Deploy the Git package and install Python 3
and the tools you use.

### Workspace sessions

Start `nvim` or `nvim .` from the workspace's global directory. Auto-session saves the layout,
folds, cursor positions and global/tab/window directories under `stdpath("data")/sessions`. File
arguments, home and `/` bypass automatic session handling. Explorer-only and Git-message-only
windows bypass autosaving. Directory and branch changes leave the active session in place. Sessions
omit terminal processes and live debugger state.

`<Space>ws` saves, `<Space>wa` toggles autosave, and `<Space>wr` opens the session picker. Enter
saves the current workspace and restores the selected session. Alt+Backspace deletes it, Ctrl+s
switches to the alternate session, Ctrl+y copies it, and Ctrl+d scrolls its preview. Use
`:AutoSession restore` for the current directory. Session saves close CodeDiff and debugger UI/REPL
windows. Source buffers and the running debugger are preserved.

### Project tasks and debugging

Start Neovim from the project root. Add project tasks to `.vscode/tasks.json` in VS Code task
format. Use `:OverseerRun` to choose a task and `:OverseerToggle` to show or hide the task list.

`<Space>dc` offers debug profiles from `.vscode/launch.json` in the current working directory.
`CodeLLDB: Launch file` and `lldb` or `codelldb` launch profiles with
`"program": "${command:pickFile}"` prompt for the executable directory. Press Tab to complete an
absolute or relative directory path. You can enter a linked directory such as `.vscode/run`
directly. Press Enter to search that directory and select an executable, or Escape to cancel.
`${command:pickExecutable}` is an alias for the same picker. Set `preLaunchTask` in a debug profile
to the task's `label` to run it before launching the debugger.

### Git and quickfix

`<Space>gd` reviews the current file with CodeDiff. `<Space>gt/gT` toggles repository review or
shows staged changes. In CodeDiff use `<Space>ge/gE` to focus/toggle the Explorer and `q` to close a
view. `:DiffView close` closes every CodeDiff view and clears its scratch buffers. CodeDiff serves
as a review view. Stage or resolve changes through Gitsigns, Lazygit or Git.

`<Space>gid` toggles an inline diff against the index and `<Space>gP` previews one hunk inline. `]c`
/ `[c` navigate hunks. `<Space>gs/gr` stages/resets a hunk and uppercase suffixes apply to the
buffer. `<Space>gq/gQ` fills quickfix from the current buffer or every buffer. Review matches in
`:copen` before using `:cfdo %s/old/new/ge | update`. Inside quickfix or the location list,
`<Space>es/ec/ew` filters by severity, shows source context or toggles wrapping. Filter and context
actions create a new list history entry. As in Zed, `g<Space>` opens the result and `Ctrl+w` then
`Space` opens it in a new split. The original `Enter` and `Ctrl+w` then `Enter` still work.

With the Git package deployed, `git difftool` opens `nvimdiff`. Use `git mergetool` with `ec` on
`PATH` for regular file conflicts. In ec, `n/p` moves between blocks, `o/t/b` takes ours, theirs or
both, and `e` opens the editor. Resolve every block, write with `w`, then quit with `q`. The Git
launcher handles standard seven-character conflict markers. Resolve custom-width markers manually or
choose a different mergetool. Install ec with `brew install ec`, the Windows Scoop bundle, or the
releases page. [ec releases](https://github.com/chojs23/ec/releases)

### Editing and navigation

- `>` and `<` start two-character Leap searches. Enter the target label even for one match. Use
  `f/b` to cycle after jumping. `f/F/t/T` search one character within the visible window and `;` /
  `,` repeat or reverse that search.
- `n/N` and `Ctrl+d/u` center the window after moving. MiniBracketed owns buffer, quickfix,
  location-list and diagnostic navigation with `[b/q/l/d` and `]b/q/l/d`. It also provides `[/` /
  `]/` for comment blocks and suffixes `x/f/j/o/y` for conflicts, files, jumps, old files and yank
  history. `[e/w` and `]e/w` filter diagnostics to errors or warnings.
- `Ctrl+h/j/k/l` moves text with MiniMove. `S/J` splits/joins structured lines. `sa/sd/sr`
  adds/deletes/replaces surroundings, `sf/sF` finds and `sh` highlights them.
  `<Space>xe/xx/xm/xr/xs` evaluates, exchanges, multiplies, replaces or sorts text. Sort a linewise
  Visual selection to sort whole lines and keep them selected.
- `<Space>is/it` converts leading indentation on the line or selection and sets buffer options.
  `<Space>fu` converts the file to Unix line endings in Normal mode and removes literal trailing CR
  from selected lines in Visual mode. `<Space>fe` saves or reopens with a chosen encoding, prompting
  before discarding unsaved changes. `<Space>fl` saves with chosen line endings.
- `<Space>tw` trims trailing whitespace and final blank lines. `<Space>ast/vw` toggles autosave or
  visible whitespace. Manual saves and autosaves trim final blank lines in normal text buffers.
- `gnn` starts node selection. In Visual mode, `grn/grc` grows to a parent and `grm` shrinks to a
  child. The mappings support counts and fall back to LSP selection without a parser. On Neovim
  0.13+, Visual `Q` adds cursors on selected lines. In Normal mode `Q` toggles a cursor at the
  current position. `q=` toggles follow mode, `[m` / `]m` moves between cursors, `<Space>mc` clears
  the group and `gQ` restores it. Use `zq*` for occurrences of the word under the cursor and `gv` to
  select the matches.
- Insert `Ctrl+Space` opens completion or toggles its docs. `Ctrl+g s` lists snippets and `Ctrl+y`
  accepts a result. Tab and Shift+Tab move between snippet placeholders. Ghost text clears after
  cursor-only movement. Tiny-cmdline centers `:`; search stays below the buffer.
- In an LSP buffer, `gd` goes to the definition, `gpd/gpy/gpc/gpr/gpi` opens a preview and `gpq`
  closes them. `Ctrl+s ca` previews code actions. `Ctrl+s l/L` toggles buffer/global inlay hints,
  and `Ctrl+s u/U` toggles local/global symbol usage. Native `gr*` LSP mappings are available.
- `:CTags lang=C++ exclude=generated` writes `.tags` asynchronously in the invocation cwd. It also
  excludes `build`, `dist` and `run` and reports the subprocess result.

### Multiplexers and clipboard

In Normal mode, `Alt+h/j/k/l` moves through editor splits into adjacent mux panes and `Alt+arrows`
resizes. Movement stops at the outer edge. Zellij movement stays within the tab. Compare the
[tmux notes](../tmux/README.md) and [Zellij integration](../zellij/README.md#neovim-integration) for
the outer key handlers.

Inside tmux, yanks send OSC 52 writes to the terminal and update tmux's paste buffer. Normal-mode
paste reads the tmux buffer. Use the terminal's paste shortcut for text from another desktop app.
SSH outside tmux uses Neovim's OSC 52 provider. When the terminal can write but cannot read OSC 52
clipboard contents, paste with the terminal shortcut in Insert mode.

## Formatting

`<Space>cf` formats the buffer or a characterwise or linewise Visual selection. In Visual block mode
it warns and leaves the buffer unchanged. For formatters without range support, Conform may include
adjacent lines in the same diff hunk.

Manual saves format by default. Autosaves skip formatting. C/C++ prefers clangd with clang-format as
fallback, Python prefers Ruff's LSP with `ruff format` as fallback, and CMake and Lua use Gersemi
and StyLua.

Put `.nvim.json` in the project directory. Each named buffer uses the closest ancestor file. This
example turns off format-on-save except for C++ and formats that filetype with clang-format alone.

```json
{
  "formatting": {
    "format_on_save": false,
    "filetypes": {
      "cpp": {
        "format_on_save": true,
        "formatters": ["clang-format"],
        "lsp_format": "never"
      }
    }
  }
}
```

A `formatters` array replaces the default formatter list. An empty array opts out of external
formatters. A malformed array produces a warning and keeps the default list. Use `lsp_client` to
limit LSP formatting to one client, or `lsp_format` to control when to use LSP. Manual formatting
remains available when format-on-save is off. Associate the repo-owned schema with `.nvim.json` in
your editor, or set `"$schema"` to its path.
[Project settings schema](../setup/schemas/nvim-settings.schema.json)

## Recovery and verification

- If deployment conflicts with an older standalone `nvim-pack-lock.json`, move the older file aside
  and redeploy or restow `nvim`. `vim.pack` uses the linked lockfile for missing packages.
- On startup trouble, compare with `nvim --clean` and inspect `:messages` and `:checkhealth`. For a
  missing binding, check `:verbose nmap {keys}` in the affected buffer and review the corresponding
  entry in the lockfile. Use `:ConformInfo` or `:checkhealth vim.lsp` for formatters and language
  servers.
- To restore an installed plugin to its locked revision, use
  `:lua vim.pack.update({"plugin-name"}, {target="lockfile"})` and restart. For maintenance, stage
  the locked revisions in disposable XDG directories and use the checks in the architecture doc.
  [Loader and verification notes](docs/architecture.md)
- For the project settings regression, run `nvim --clean -l setup/tests/nvim-formatting.Tests.lua`
  from the repository root. See current platform and provider limitations in the
  [maintenance audit](docs/maintenance-audit.md).
