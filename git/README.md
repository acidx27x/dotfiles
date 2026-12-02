# Git and review tools

The Unix profiles deploy Git, Lazygit, Tig, tuicr and Broot with Stow. The Windows `all` profile
deploys their main configs with Dotter. Git's config lives at `~/.gitconfig`. Check the package
selection and target files in the [Stow guide](../stow.md) or [Windows guide](../windows.md).

## Terminal tool shortcuts

| Host           | Broot         | Yazi          | Lazygit       |
| -------------- | ------------- | ------------- | ------------- |
| Neovim and Zed | `Space tb`    | `Space ty`    | `Space tg`    |
| Zellij         | `Ctrl+p`, `b` | `Ctrl+p`, `y` | `Ctrl+p`, `g` |
| tmux           | `Ctrl+b`, `b` | `Ctrl+b`, `y` | `Ctrl+b`, `g` |

The `git` package deploys the editor launcher at `~/.config/dotfiles/tui.py` on Unix and Windows. It
uses Python 3 and the tools on `PATH`. Zed also needs its `zed` or `zeditor` CLI on `PATH`. The
editor shortcuts start in the active file's directory, with the editor's working directory as a
fallback. Lazygit starts at that directory's Git worktree root.

Broot starts ready for typing. `Enter` descends into a directory or opens the selected file and
search line in the editor. In Yazi, mark several files with `Space` before opening them, or quit
with `q` to cancel. In Lazygit, `e` opens a file or diff line in the editor. Patch editing with `E`
waits for the temporary patch to close in Zed or in a terminal Neovim session. Lazygit loads
repository-specific editor commands after the launcher overlay, so those commands take precedence
when defined.

Zellij and tmux launch from the focused pane and use the tools' usual editor settings. Use `br` from
the shell when you want Broot to change that shell's working directory.

## Editor handoff

The shell profiles supply `EDITOR=nvim` when no editor is set, with the PowerShell profile checking
that `nvim` is available first. A local editor choice can take precedence through the shell or the
application. In a disposable repository, try `EDITOR=nano lazygit` and press `e` on a changed file
whose name contains spaces. In a focused diff, press `e` on a source line and check the cursor
position. To check patch editing, use `E` on a changed line and close the editor to return to
Lazygit.

On Windows, the Scoop bootstrap adds Neovim shims for missing `vim` and `vi` commands. These supply
the Lazygit and tuicr fallbacks in `cmd.exe` and PowerShell without the profile. For an existing
Scoop installation, use `scoop shim add vim nvim` or `scoop shim add vi nvim` for each missing
command.

- Lazygit uses supported editor presets to supply file, line and wait arguments. It checks Git's
  `core.editor`, then `GIT_EDITOR`, `VISUAL` and `EDITOR` to choose a preset. For a custom editor
  command, use Lazygit's local `os.edit*` settings.
  [Lazygit editor configuration](https://github.com/jesseduffield/lazygit/blob/v0.66.3/docs/Config.md#configuring-file-editing).
- tuicr uses `EDITOR` for `e` or `:edit`. For example, `EDITOR='code --wait' tuicr -w` waits for VS
  Code to close the selected file. Terminal editor handoffs already wait for the command to exit.
  [tuicr review actions](https://github.com/agavra/tuicr/blob/v0.28.0/docs/KEYBINDINGS.md#review-actions).
- Tig's `e` uses its native editor resolution. For a focused line check, open `tig grep needle`,
  select the matching line and press `e`. In a shell or multiplexer, Broot's `Enter` on a text file
  expands `$EDITOR` and passes `+line` for editors such as Neovim and Nano. Try a Broot content
  search such as `c/needle` to check the jump.
  [Tig editor configuration](https://jonas.github.io/tig/doc/tig.1.html#_environment_variables) ·
  [Broot verbs](https://dystroy.org/broot/conf_verbs/).

`git var GIT_EDITOR` reports the command Git resolves for commit messages. `git difftool` uses
`nvimdiff`, and the shell fzf actions labeled `nvim` open the selection with Neovim.

## Review from Lazygit

- `Alt+H` browses history in Tig and `Alt+B` opens blame. In Commit Files they start from the
  selected commit.
- `Alt+T` opens tuicr for uncommitted changes, a selected commit, or the branch range from a base
  you enter. `Alt+R` reviews just the selected file.
- Bash and Zsh layer the Lazygit clipboard config inside tmux. A caller-supplied `LG_CONFIG_FILE`
  takes precedence. [tmux popup and clipboard setup](../tmux/README.md#lazygit).

If Git's `ec` merge tool stops on a custom conflict-marker width, choose an installed tool that
accepts those markers and run `git mergetool --tool=<name>`. Run `git status` and inspect the
resolved file before staging it.
