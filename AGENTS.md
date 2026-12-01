# Maintaining these dotfiles

Each Unix package mirrors its paths under the user's home. Follow the selection and folding rules in
`setup/stow.sh` and the two lists in `stow/profiles/`. Windows destinations are explicit in
`windows/dotter/global.toml`. Package installation has its own entrypoints under `setup/`. Start
with the [quick start](README.md) and the [deployment instructions](setup/AGENTS.md).

- Trace a change from the deployed entrypoint to its consumers, including machine-local overrides.
  For a shortcut, follow the terminal, multiplexer, shell and editor. Preserve existing actions,
  platform differences and recovery paths.
- For cross-package work, plugin lifecycle changes or an unexplained failure, use the existing
  explorer to trace the baseline, a worker for each independent block and a reviewer to exercise the
  result. Coordinate shared files through the lead. Handle small, understood edits directly.
- Use [Neovim maintenance](.agents/skills/dotfiles-nvim-maintenance/SKILL.md) for Lua API changes,
  audits and upgrades, [shell conventions](.agents/skills/dotfiles-shell-conventions/SKILL.md) for
  shell workflows, and [appearance preferences](.agents/skills/ui-theme-preferences/SKILL.md) for
  visual decisions. Upgrade tools or plugins only on request.
- Run checks locally on demand. Reproduce failures with disposable homes or projects and run the
  same entrypoint after the fix. Name any checks that still require another OS or an interactive
  session. Follow [formatting](.agents/skills/dotfiles-formatting/SKILL.md) for the final pass.
- For a small app config, exercise its consumer against the deployed fixture. For example, inspect
  Worktrunk with `wt config show --format json` (`git-wt config show --format json` on Windows), run
  `mise config get --global tools`, render a Starship prompt in a linked worktree, or run
  `clang-tidy --verify-config`. Use the config’s declared schema when available and confirm it
  rejects a bad value as well as accepting the real file.
- Keep repository instructions outside deployed trees. The root README owns the shortest working
  installation paths, the platform guides own deployment and recovery, and package docs own
  deliberate overrides and cross-tool workflows. Check documented flags against the parser, run
  changed examples on fixtures where possible, and repair incoming links when consolidating docs.
