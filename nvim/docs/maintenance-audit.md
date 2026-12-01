# Open Neovim maintenance findings

## Python, CMake and debugging

The locked Linux fixture attached clangd to the first C++ buffer and skipped the absent Ruff and ty
servers on a Python buffer. Neocmake and CodeLLDB were also absent. To close this gap, launch the
fixture with the servers installed, open Python and CMake files on the command line, and verify
which client attaches and formats each file. Exercise both launch and attach in CodeLLDB.

## Terminal and platform integrations

The headless checks exercised first-file hooks, repeated DAP mapping, CodeDiff cleanup and the fzf
preview layout callback. Physical key delivery, preview redraw, Windows picker latency and OSC 52
clipboard round trips still need a terminal session. Repeat the checks in tmux and Zellij, including
WSL and SSH, and exercise native multicursor editing on the deployed Neovim 0.13 build.

## Optional dependencies

The completed Linux health report lists missing Ruff and StyLua formatters, optional fzf media
viewers and several language provider dependencies. The Zellij backend reports an error when the
check runs outside a Zellij session. Run the affected health check in the user's session and
exercise the corresponding formatter, provider or multiplexer action when its dependency is
available.
