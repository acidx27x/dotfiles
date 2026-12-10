# Neovim architecture

## Startup and deferred setup

`init.lua` enables the Lua loader, establishes core options and mappings, registers packages, then
configures plugins, LSP and the colorscheme. MiniClue initializes after the startup mapping set is
present. MiniNotify precedes modules that emit notifications. The package lists and groups are in
[spec.lua](../.config/nvim/lua/plugins/spec.lua), with revisions in
[nvim-pack-lock.json](../.config/nvim/nvim-pack-lock.json).

1. `plugins.spec.setup()` calls `vim.pack.add` for eager packages. Its optional call uses a no-op
   `load` callback. These packages are registered during startup and stay off the runtimepath until
   their feature loads. `vim.pack.get()` can show `active = true` for packages registered this way.
   Check each package path against `nvim_list_runtime_paths()` to observe loading.
2. `plugins.spec.load(group)` adds paths and sources plugin files through ordered `packadd` calls
   once per group. DAP adds `nvim-nio` and `nvim-dap` before UI and virtual text, Harpoon adds
   Plenary first, and goto-preview adds its logger first.
3. `plugins.lazy.load(group, module)` runs the config module's `setup()` once. Mapping wrappers
   still run their action on every press. A module can register keys as soon as it is required,
   before its plugin enters the runtimepath.

The `buffer_ui` group loads on the first `BufReadPre`, `BufNewFile` or `TabNew`. CodeDiff opens a
tab before reading its panes, so its first invocation can take the `TabNew` path. Smart-splits is
eager and selects one optional backend when the matching session variable and executable are
present. tmux takes priority. Clipboard selection uses the same mux check. Use the actual hook or
mapping to verify setup timing. [Native package help](https://neovim.io/doc/user/pack.html)

Overseer registers its commands at startup. The DAP group's setup enables Overseer's `preLaunchTask`
integration on first use, keeping the debugger deferred when running tasks alone. Overseer owns its
task output buffers. The global `TermClose` handler skips buffers marked with `b:overseer_task` so
Neovim can close them without a buffer deletion error.

### File events and external tools

LSP configurations inherit roots and callbacks from nvim-lspconfig and merge Blink capabilities with
Neovim defaults. The `FileType` hook resolves the server executable before enabling it, which allows
the first buffer to attach. If the server is absent, the hook can try again on a later buffer. On
attach, the config installs buffer-local mappings and uses LSP folding where supported. Tree-sitter
highlighting stops for servers that provide semantic tokens. Neocmake's formatter and semantic
tokens are disabled. Gersemi handles CMake formatting and passes `--line-ranges` when formatting a
range.

Config-owned launches use `core.tools` to resolve executables and pass the resolved command to the
caller. CodeLLDB checks availability when DAP asks for the adapter. CTags uses an argv list and
captures the invocation's cwd before its async launch. Project marker search shell-escapes the
resolved `rg` before passing its command to fzf-lua. Grug-far receives the path as engine
configuration. Conform takes resolved command strings and owns missing-formatter diagnostics and LSP
fallback. General fzf-lua pickers resolve their own fzf/grep/file commands. Blink's build invokes
`cargo`, and Tree-sitter's installer invokes `tree-sitter`, `curl` and `tar`. `tree-sitter build`
chooses the C compiler, including one set through `CC`.

The Conform policy looks up `.nvim.json` from the buffer's path. An invalid formatter array leaves
that filetype's default list in place. The regression fixture exercises the function passed to
Conform at setup. Validate editor changes against the
[schema](../../setup/schemas/nvim-settings.schema.json) and exercise manual formatting plus a save.

## Integration exceptions

### Debugger UI cleanup

DAP UI closes when nvim-dap clears the last session, including when the adapter disconnects before
sending an exit event. A queued launch or attach response can arrive after session cleanup, so the
UI opens only while that session is live. To verify cleanup, run `:DapTerminate` against an adapter
that answers `terminate` or `disconnect` without sending `exited` or `terminated`. The panes should
close. An adapter that drops its connection immediately after the launch response should also leave
no DAP panes behind.

### CodeLLDB executable picker

The CodeLLDB configuration wraps nvim-dap's `dap.expand_variable` listener to route
`${command:pickFile}` in the `program` field to the adapter's `enrich_config` hook. At the locked
`cfa2d58` revision, nvim-dap expands that placeholder before it calls the adapter. To verify the
override, launch an `lldb` profile with the placeholder, enter a link to a sibling directory, and
select an executable from that directory.

### Terminal picker handoff

Broot and Yazi return selections through a per-launch file. Neovim closes the terminal float when
the picker exits and then opens the selection in the originating window. Check both outcomes with
`<Space>tb`: search for text with `c/needle` and press Enter to jump to the match, then reopen and
quit with Escape at the root or with `:q`. With `set nohidden` and an unsaved change, selecting a
different file should close the float and show the buffer-switch error while keeping the change.
Lazygit uses RPC for file handoff. Its float hides while editing and `<Space>tg` reveals the same
terminal job.

### CodeDiff session cleanup

The auto-session pre-save hook closes CodeDiff through `codediff.ui.lifecycle`, then removes review
panels, placeholder panes and revision buffers left hidden after closing. It preserves ordinary
source buffers and respects a refused close. The auto-session hook also closes already loaded DAP
UI/REPL windows before generic unsupported-window cleanup. Auto-session honors a hook veto during
automatic saves and allows explicit saves.

To check the cleanup, create a tracked file, modify it, open `:CodeDiff` and wait for the review
panes. Save with `:AutoSession save`. Check that the CodeDiff tabs and scratch buffers are gone, the
source buffer is still valid, and the session restores without tool panes. At the locked `eee54e7`,
the lifecycle close alone leaves the two numbered placeholders and the Explorer buffer after a
repository review.
[CodeDiff cleanup implementation](https://github.com/esmuellert/codediff.nvim/blob/eee54e78e6f152a6eb03b090e95f7576c96a5ad9/lua/codediff/ui/lifecycle/cleanup.lua)

### fzf-lua preview position

The terminal-buffer `Alt+o` mapping chooses a rotation direction based on the current preview
position. It keeps the common top/right toggle while retaining the upstream clockwise rotation bound
to F5. At locked `a831269`, the built-in clockwise action visits four sides. Open the file picker,
invoke `Alt+o` twice, and check top, right, then top. Rotate twice with F5 to reach the bottom and
verify that `Alt+o` takes it back to the right. Verify preview redraw as well as key delivery when
changing this callback.
[fzf-lua window implementation](https://github.com/ibhagwan/fzf-lua/blob/a8312697c30b4d3b110fa3dc56e3699107aed9a0/lua/fzf-lua/win.lua)

Windows file pickers disable icon rendering to avoid the observed per-open delay. Unix uses
MiniIcons. Both use fzf's dark palette. During an explicit upgrade, review the locked-to-candidate
changes and repeat each affected check in a disposable copy with its workaround removed. Compare the
behavior before deciding whether to keep the callback.

### MiniClue in quickfix and location lists

MiniClue skips these unlisted buffers by default. Register its triggers for filetype `qf` when a
list opens, when focus returns to it, and when macro recording ends in it. MiniClue treats Enter as
confirmation during a query, so leave the `Ctrl+w` and `z` prefixes to Neovim. Open a populated list
with `:copen` or `:lopen`, then pause after `Space e` to see the list actions. In quickfix, press
`Ctrl+w` followed by Enter to open the result in a new split.

## Verification

Copy the config and lockfile, create disposable XDG config/data/state/cache directories and stage
the locked checkouts there. Inspect `:lua vim.print(vim.pack.get())` and compare the copies of the
lockfile before and after startup. For an empty launch, verify that optional packages are registered
and stay off the runtimepath. Open an existing C++ file and a new file in separate processes to
verify first-file hooks. Press `<Space>dt` twice to open and close the REPL and check that setup
runs once. Exercise a feature with an absent executable and with a valid local path.

Activate the optional groups being checked and run `:checkhealth`. Wait for the report to finish,
then inspect the report buffer and `:messages`. See the [maintenance audit](maintenance-audit.md)
for environment limitations.

For authorized updates use `vim.pack.update({ "package-name" })` and inspect the lockfile diff.
Tree-sitter's package hook updates parsers on upgrade. After removing a plugin's spec, setup and
consumers, restart and run `vim.pack.del({ "package-name" })` in a session where it is inactive to
remove its checkout and lock entry.
[Maintenance skill](../../.agents/skills/dotfiles-nvim-maintenance/SKILL.md)
