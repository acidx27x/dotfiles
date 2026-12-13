# Zellij shortcuts

The [local config](.config/zellij/config.kdl) overrides shortcuts from the
[Zellij 0.46.1 default preset](https://github.com/zellij-org/zellij/blob/v0.46.1/zellij-utils/assets/keybinds/default.kdl).
`Ctrl+P`, then `n` means press the keys in sequence. `Ctrl+P` by itself enters Pane mode.

Most shortcuts below work outside Locked mode. Press `Alt+Q` or `Ctrl+G` to lock or unlock.

## Common shortcuts

| Shortcut           | Action                                            |
| ------------------ | ------------------------------------------------- |
| `Alt+Q` / `Ctrl+G` | Toggle Locked and Normal modes                    |
| `Alt+H/J/K/L`      | Focus an adjacent pane or stack; stay in this tab |
| `Alt+Arrow`        | Resize toward the arrow direction                 |
| `Alt+N` / `Alt+P`  | Next / previous tab                               |
| `Alt+F`            | Show or hide floating panes                       |
| `Alt++` or `Alt+=` | Increase pane size                                |
| `Alt+-`            | Decrease pane size                                |
| `Alt+[` / `Alt+]`  | Previous / next swap layout                       |
| `Alt+9` / `Alt+0`  | Move the current tab left / right                 |
| `Alt+Shift+P`      | Toggle group marking                              |
| `Ctrl+Q`           | Detach from Zellij                                |

| Shortcut | Mode entered |
| -------- | ------------ |
| `Ctrl+P` | Pane         |
| `Ctrl+T` | Tab          |
| `Ctrl+N` | Resize       |
| `Ctrl+H` | Move         |
| `Ctrl+S` | Scroll       |
| `Ctrl+O` | Session      |
| `Ctrl+B` | Tmux         |

| Shortcut      | Plugin                         |
| ------------- | ------------------------------ |
| `Ctrl+Y`      | Room (tab search)              |
| `Alt+Y`       | Zellij Palette (action search) |
| `Alt+Shift+Y` | Forgot (shortcut reference)    |
| `Alt+Shift+M` | Harpoon (favorite panes)       |

## Pane mode (`Ctrl+P`)

| Key                 | Action                                 |
| ------------------- | -------------------------------------- |
| `h/j/k/l` or arrows | Focus a pane                           |
| `;`                 | Focus the last pane                    |
| `b` / `y` / `g`     | Open Broot / Yazi / Lazygit            |
| `n`                 | New pane                               |
| `r` / `d`           | Split right / down                     |
| `s`                 | New stacked pane                       |
| `Shift+S`           | Toggle stack titles between row/column |
| `x`                 | Close focused pane                     |
| `c`                 | Rename pane                            |
| `f` / `Shift+f`     | Fullscreen / fullscreen without UI     |
| `e`                 | Toggle tiled or floating for this pane |
| `w`                 | Show or hide floating panes            |
| `i`                 | Toggle pinned floating pane            |
| `p`                 | Switch focus                           |
| `z`                 | Toggle pane frames                     |
| `Shift+Z`           | Toggle tab and status bars             |
| `u`                 | Mute or unmute pane notifications      |

Broot, Yazi, and Lazygit open in a floating pane from the focused pane's directory and close on
exit. Type to filter immediately in Broot. Each tool uses its usual editor configuration. Use `br`
from a shell to change that shell's directory.

## Tab mode (`Ctrl+T`)

| Key                       | Action                              |
| ------------------------- | ----------------------------------- |
| `h/k` or left/up arrow    | Previous tab                        |
| `j/l` or right/down arrow | Next tab                            |
| `1`–`9`                   | Go to tab by position               |
| `n` / `x`                 | New / close tab                     |
| `r`                       | Rename tab                          |
| `s`                       | Toggle synchronized input           |
| `b`                       | Break pane into a new tab           |
| `[` / `]`                 | Break pane to the left / right      |
| `Tab`                     | Toggle between current and last tab |
| `u`                       | Mute or unmute tab notifications    |

## Resize (`Ctrl+N`) and Move (`Ctrl+H`) modes

| Mode   | Key                 | Action                                      |
| ------ | ------------------- | ------------------------------------------- |
| Resize | `h/j/k/l` or arrows | Increase size toward left/down/up/right     |
| Resize | `Shift+h/j/k/l`     | Decrease size toward left/down/up/right     |
| Resize | `+` / `=` / `-`     | Increase / increase / decrease overall size |
| Move   | `h/j/k/l` or arrows | Move pane left/down/up/right                |
| Move   | `n` / `Tab` / `p`   | Move pane forward / forward / backward      |

## Scroll (`Ctrl+S`) and Search (`Ctrl+S`, then `s` and `Enter`) modes

| Mode   | Key                       | Action                                     |
| ------ | ------------------------- | ------------------------------------------ |
| Both   | `j/k` or down/up arrow    | Scroll down/up                             |
| Both   | `h/l` or left/right arrow | Page up/down                               |
| Both   | `u/d`                     | Half page up/down                          |
| Both   | `Ctrl+B` / `Ctrl+F`       | Page up/down                               |
| Scroll | `[` / `]`                 | Previous / next shell prompt               |
| Scroll | `m`                       | Select command at scroll position          |
| Scroll | `c` / `e`                 | Copy last command output / edit scrollback |
| Scroll | `s`                       | Start search                               |
| Search | `n` / `p`                 | Next / previous result                     |
| Search | `c` / `o` / `w`           | Toggle case / whole word / wrap            |

`PageUp` and `PageDown` also work in Scroll and Search modes. In Scroll mode, `Alt+H/J/K/L` focuses
another pane without changing tabs, and `Alt+Arrow` resizes a pane; both return to Normal mode.

## Session (`Ctrl+O`) and Tmux (`Ctrl+B`) modes

| Mode    | Key                   | Action                                                  |
| ------- | --------------------- | ------------------------------------------------------- |
| Session | `a` / `c` / `l` / `p` | About / configuration / layout manager / plugin manager |
| Session | `s` / `w`             | Share / session manager                                 |
| Session | `i` / `n`             | Open Inbox / jump to next pane needing attention        |
| Session | `Tab`                 | Toggle between sessions                                 |
| Session | left/right arrow      | Go back/forward in session history                      |
| Session | `r`                   | Rename the session                                      |
| Session | `u`                   | Mute or unmute session notifications                    |
| Session | `f`                   | Toggle host fullscreen                                  |
| Session | `[` / `]`             | Focus guest / host session                              |
| Session | `d`                   | Detach                                                  |
| Tmux    | `h/j/k/l` or arrows   | Focus a pane, then return to Normal                     |
| Tmux    | `c` / `n` / `p`       | New / next / previous tab                               |
| Tmux    | `"` / `%`             | Split down / right                                      |
| Tmux    | `o` / `z`             | Next pane / toggle fullscreen                           |
| Tmux    | `x`                   | Close focused pane                                      |
| Tmux    | `,` / `[`             | Rename tab / enter Scroll mode                          |
| Tmux    | `Space`               | Next swap layout                                        |
| Tmux    | `d`                   | Detach                                                  |
| Tmux    | `Ctrl+B`              | Send a literal `Ctrl+A` to the pane                     |

The Inbox shows panes that need attention across sessions. Its live preview lets you inspect or
interact with a pane before switching to it. Within the session manager, `Tab` switches between
the session list and Inbox. See the [Inbox guide](https://zellij.dev/documentation/inbox.html).

`Enter` or `Esc` returns from most modes to Normal. In a rename prompt, `Enter` accepts the name
and `Esc` restores the old name and returns to Pane, Tab or Session mode. `Ctrl+C` returns to Normal
from rename prompts. In Scroll and Search modes, `Ctrl+C` jumps to the bottom of scrollback and
returns to Normal.

## Neovim integration

`Alt+H/J/K/L` navigates Neovim splits in Normal mode and continues into Zellij panes at an editor
edge. It never changes Zellij tabs. `Alt+Arrow` resizes Neovim splits and hands resizing to Zellij
when needed. The tab shortcuts remain available while Neovim is focused. Outside Neovim, these keys
act on Zellij panes directly. New panes use `Ctrl+P`, then `n`.

The Neovim configuration keeps smart-splits loaded for local splits and activates its Zellij backend
only inside Zellij with the executable available. The Zellij side uses
[vim-zellij-navigator 0.3.0](https://github.com/hiasr/vim-zellij-navigator/releases/tag/0.3.0), with
separate letter-navigation and arrow-resize instances. Each instance asks for permission on first
use; review and grant its read-state, change-state, and stdin permissions to enable routing. Start a
new session after changing plugin aliases. Manual Locked mode (`Alt+Q`) still passes these keys to
the focused application.

Neovim splits resize by two cells. Zellij panes use Zellij's native resize increment.

## Approving a plugin permission prompt

If a floating plugin asks for permission but you cannot focus its pane:

1. Run `zellij action list-panes --all` and find the plugin's `PANE_ID` (for example, `plugin_3`).
2. Check the requested permissions. Only if you trust the plugin and accept those permissions, send
   `y` directly to its pane:

   ```sh
   zellij action write-chars --pane-id plugin_3 "y"
   ```

3. If that does not work, try:

   ```sh
   zellij action send-keys --pane-id plugin_3 "y"
   ```

Replace `plugin_3` with the ID from your own output; plugin IDs can change between sessions. `Alt+F`
shows or hides all floating panes but does not switch focus between them.
`zellij action focus-pane-id plugin_3` may not focus a plugin's permission dialog.
