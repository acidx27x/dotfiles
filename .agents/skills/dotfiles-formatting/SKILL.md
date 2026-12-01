---
name: dotfiles-formatting
description: >-
  Apply this repository's editor and formatter configuration when checking or formatting files
  in the dotfiles repository. Use for formatter selection, scoped formatting, and diagnosing
  formatting-check failures; do not use for unrelated repositories.
---

# Dotfiles formatting

Use the repository configuration as the source of truth; do not duplicate all formatter settings in
this skill. Before changing formatting configuration, inspect the relevant rules in `.editorconfig`,
`.dprint.jsonc`, `.PSScriptAnalyzerSettings.psd1`, `.dprint-powershell.ps1`, and any
language-specific config such as `llvm/.clang-format`.

## Configured conventions

- `.editorconfig` supplies editor defaults: UTF-8, LF, final newline, trimmed trailing whitespace,
  and a 100-column soft limit. Most files use two-space indentation; Python uses four spaces and an
  88-column limit; Makefiles use tabs; `.bat` and `.cmd` use CRLF. Markdown preserves trailing
  whitespace for Markdown syntax.
- `.dprint.jsonc` runs the configured dprint plugins for JSON/JSONC, Markdown, TOML, YAML, KDL,
  shell, and Lua. It also routes PowerShell through `.dprint-powershell.ps1`.
- Shell style is configured for shfmt in both `.editorconfig` and `.dprint.jsonc`: two spaces, no
  simplification, no forced next-line binary operators/functions, no spaces after redirects, and
  indented `case` clauses. `.brushrc` is an extra shfmt association. shfmt already recognizes `.zsh`
  and conventional Zsh startup filenames; add associations only for additional file names. The
  pinned dprint shfmt plugin is independent of the Homebrew shfmt binary and currently bundles shfmt
  3.14.1, including Zsh support.
- PowerShell formatting uses `pwsh` (PowerShell 7 or newer) and PSScriptAnalyzer 1.25.0 or newer. If
  either dependency is unavailable, report the formatter failure; do not treat skipped files as
  successfully checked or remove them from formatting without authorization.
- Respect dprint's configured exclusions, including lock files, `zed/**`, and `ssh/**`. Do not
  change exclusions or formatter coverage unless requested.

## Scoped formatting workflow

1. Check the working tree and select only requested files covered by `.dprint.jsonc`. Group
   independent formatting requests by package when the user asks for separate reviews or commits.
2. For implementation work, run the behavior checks and resolve review findings first. Verify the
   changed documentation against the actual command parser and disposable examples. Check links to
   moved files and sections. See
   [Canonical's documentation verification skill](https://github.com/canonical/kernel-docs/blob/main/.github/skills/documentation-verify/SKILL.md).
3. Run `dprint fmt` and `dprint check` with the explicit changed paths. When checking a whole
   package on request, pass its directory. For shell changes also use `bash -n` or `zsh -n` and run
   affected workflows. For PowerShell use the configured exec formatter.
4. Review the final diff, run `git diff --check` and report any unavailable formatter or excluded
   file separately from successful checks.
