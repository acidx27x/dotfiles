---
name: dotfiles-shell-conventions
description: >-
  Apply this repository's conventions when adding, editing, reviewing, or refactoring Bash,
  Zsh, or PowerShell startup files, helpers, functions, and conf.d modules, or when changing
  shell package layouts. Use for shared behavior, shell-native idioms, fzf integration,
  diagnostics, optional commands, deployment layout, and validation. Do not use for unrelated
  languages or one-off shell commands outside this repository.
---

# Dotfiles shell conventions

Keep changes small, behavior-driven, and native to the target shell. Do not copy an implementation
verbatim between shells when a shell has a clearer native form. PowerShell currently ports only a
subset of Bash and Zsh features; do not assume full parity is required.

## Workflow

1. Read the target file and corresponding files in other shells when the feature exists there.
2. Identify shared behavior, shell-specific behavior, compatibility limits, and local style.
3. Make the minimum change needed and preserve unrelated working-tree modifications.
4. Validate syntax, diagnostics, generated command strings, and behavior across affected shells.

## Package deployment layout

- When adding, removing, or relocating machine-local or application-generated files under a Stow
  target, determine whether the target directory must remain a real directory instead of a folded
  symlink. A `.gitignore` does not prevent applications from writing through a folded directory link
  into the repository.
- The Stow wrapper uses `--no-folding` for every package. Check the deployed directory and file
  links in a disposable home and update the local-file guidance in `stow.md` if paths change.
- PowerShell is deployed through the Windows Dotter package mapping in `windows/dotter/global.toml`.
  Keep its profile link and `.config/powershell` mapping consistent with `windows.md`.

## Shared conventions

- Keep features implemented in multiple shells behaviorally aligned where their platforms allow,
  including arguments, output, optional dependencies, key bindings, and failure behavior.
- Implement each shell using its own conventions. Share behavior, not syntax.
- Preserve lexical loading through `conf.d` and machine-local overrides through `conf.local.d`;
  PowerShell loads only `*.ps1` files from those directories during interactive startup.
- Start configuration modules with their installed path and a concise purpose comment.
- Reuse Bash/Zsh helpers such as `has-cmd`, `shell-init`, `source-if-exists`, `source-first`,
  `source-conf-dirs`, and `path-prepend`, or PowerShell's `Test-Command` and `Get-ConfigScript`,
  after the defining file has been loaded.
- Guard optional programs.
- Require explicit confirmation before destructive operations.
- Keep Bash/Zsh `functions-help` or `utils-help`, and PowerShell `Get-ShellFunction`, accurate when
  adding or removing user-facing helpers. Keep internal helpers out of user-facing catalogs.
- Preserve each shell's existing environment paths and local override behavior.
- Keep platform-specific function modules separate and source them only when the platform is
  detected, so unsupported helpers do not enter other shell environments.
- Derive names in diagnostics from shell metadata instead of repeating function or source-file names
  as string literals.

## Bash and Zsh shared conventions

- Keep return codes aligned for paired helpers: 127 for a missing required command, 2 for invalid
  usage, and 1 for other failures when the surrounding code follows that scheme.
- Propagate selection cancellation and command failures with `|| return` where appropriate.
- Quote command arguments and add `--` before user-controlled paths when the command supports it.
- Preserve XDG paths and existing local environment-loading behavior.

## Bash conventions

- Preserve compatibility with Bash 3.2 on macOS and with Brush where existing code supports it.
  Guard or avoid features introduced in later Bash releases.
- Prefer `[[ ... ]]` for tests. Quote parameter expansions used as command arguments.
- Declare function variables with `local`; use `local -a` and `"${array[@]}"` for arrays.
- Separate `local` or `export` declarations from fallible command substitutions so the assignment
  preserves their exit status. Check critical operations explicitly inside helpers called from
  conditions, where Bash can suppress `errexit`. See
  [Shell Scripting, Portability & Safety](https://github.com/fmind/dot/blob/main/skills/shell/SKILL.md).
- Use `printf` for output. Send diagnostics to stderr with `printf '...' >&2`.
- Use `FUNCNAME` for current/calling function names and `BASH_SOURCE` for source-file names.
- Use `builtin` or `command` only when intentionally bypassing an alias, function, or wrapper.
- Preserve intentional dynamic `source` and `export` patterns. Do not rewrite them solely to silence
  ShellCheck warnings.

## Zsh conventions

- Begin every non-trivial function with `emulate -L zsh` to isolate option changes.
- Prefer `[[ ... ]]` and `(( ... ))`. Simple parameters inside `[[ ... ]]` need not be quoted, but
  command arguments still must be quoted.
- Use native forms such as `<->` for integers, `${path:h}` and `${file:t}` for path parts, glob
  qualifiers such as `(N)`, `autoload -Uz`, and `unfunction`.
- Use `typeset -g`, `typeset -gx`, and `typeset -gU` for global, exported, and unique global values.
  Use the tied `path` array when changing `PATH`.
- Use `print -r --` for plain output, `print -u2 --` for diagnostics, and `print -n --` for prompts.
  Use `print -f` or `printf` only when formatting or byte-level behavior requires it.
- Use `funcstack` for current/calling function names and `%x` prompt expansion for the source file
  that defines the executing code.
- Respect `NO_CLOBBER`. Use `>|` only when an overwrite is intentional.
- Prefix a command with `command` when intentionally bypassing an alias or wrapper, such as
  `command rm`, `command mv`, or `command cat`.
- Prefer native command, function, alias, and builtin maps over emulating Bash discovery mechanisms.
- Put startup changes in the file that runs in the intended sessions. `.zshenv` loads for login,
  interactive, and non-interactive shells by default, `.zprofile` for login shells, and `.zshrc` for
  interactive shells. Exercise the affected modes with a disposable `ZDOTDIR`. See the
  [Zsh skill](https://github.com/alisonaquinas/llm-shared-skills/blob/main/skills/zsh/SKILL.md) and
  [startup file order](https://zsh.sourceforge.io/Doc/Release/Files.html#Startup_002fShutdown-Files).

## PowerShell conventions

- Target PowerShell 7 for the deployed profile. The standalone Scoop bootstrap must also run under
  Windows PowerShell 5.1. The standard `Microsoft.PowerShell_profile.ps1` dot-sources
  `~/.config/powershell/profile.ps1`, which loads `utils.ps1`, `env.ps1`, and `functions.ps1` before
  interactive `conf.d` and `conf.local.d` modules.
- Name functions with approved verbs (`Get-Verb`) and singular, descriptive nouns in PascalCase,
  including internal helpers: `Enable-Proxy`, `Get-ConfigScript`, `Invoke-FzfPathAction`.
- Preserve existing short interactive commands as aliases to native function names, using
  `Set-Alias -Name ... -Value ...`. Use full command and parameter names in scripts and key
  bindings. When renaming, update callers, diagnostics, catalogs, and `windows.md` examples
  together.
- Expose helper options as typed PascalCase parameters with descriptive names, such as `HttpProxy`,
  `BypassList`, `Query`, and `LineNumber`. Keep local variables in camelCase. Preserve native tool
  flags when forwarding arguments or constructing external commands.
- Use `param()` and parameter attributes for binding and validation rather than parsing shell-style
  options manually. Use `[CmdletBinding(PositionalBinding = $false)]` for helpers with named-only
  options; retain positional arguments where they are part of the interactive interface.
- Use PowerShell commands and automatic variables rather than translating Bash/Zsh syntax. Use
  `$PSScriptRoot` for paths relative to a script and `Join-Path` for path construction.
- Derive function names in diagnostics from `$MyInvocation.MyCommand.Name`. Prefer splatting for
  long PowerShell invocations over backtick continuations.
- Use `Test-Command` for optional executables and check module availability before importing
  optional modules. Preserve native PowerShell completion and the existing PSFzf/Atuin key bindings.
- Forward function arguments with `@args` where the existing wrapper accepts arbitrary arguments.
  Use `-LiteralPath` for user-controlled filesystem paths when the command supports it.
- Check `$LASTEXITCODE` immediately after a native command when the next action depends on its
  success. Use `-ErrorAction Stop` on a cmdlet when a surrounding `catch` should handle its
  non-terminating errors. Preserve existing `ShouldProcess` behavior and verify that `-WhatIf`
  leaves persistent state untouched. See
  [PowerShell error handling](https://github.com/alexandair/powershell-skills/blob/main/skills/powershell-error-handling/SKILL.md)
  and
  [code review](https://github.com/alexandair/powershell-skills/blob/main/skills/powershell-code-review/SKILL.md).
- Keep Windows-specific environment paths and hooks in PowerShell modules. Port Unix/WSL helpers
  only when the requested feature has a native Windows use.

## Formatting

- Treat 100 columns as a soft limit. Split commands one option or argument per line when it improves
  readability and preserves behavior.
- Wrap Bash diagnostics by combining explicit `printf` format arguments when necessary.
- Wrap Zsh plain messages using `print` arguments or safe continuations rather than copying Bash
  formatting code.
- Follow the repository's PowerShell formatter settings in `.dprint-powershell.ps1` and
  `.PSScriptAnalyzerSettings.psd1` when formatting PowerShell files.
- Do not insert whitespace or newlines into fzf actions, reload expressions, environment variables,
  or other protocol-like strings unless the consumer expects them.
- Test the exact rendered value whenever wrapping a generated command or exported option string.

## Validation

- For standalone installers and deployment scripts, use a disposable target, put a space in a
  fixture path, simulate a failure, and retry through the same entrypoint. Check the resulting files
  and links after both runs. For sourced profiles, launch an isolated shell and check the caller's
  options, load order and local overrides. Strict options in a sourced file affect the interactive
  caller. See
  [Bash defensive patterns](https://github.com/wshobson/agents/blob/main/plugins/shell-scripting/skills/bash-defensive-patterns/SKILL.md).
- For a shared binding, trace which terminal or multiplexer handles it before it reaches the shell
  or editor. Capture the exact picker action and the arguments its selected command receives.
- Run `bash -n` on every modified Bash file.
- Run targeted ShellCheck checks on modified Bash files when ShellCheck is available. Distinguish
  intentional existing warnings about dynamic sources and exports from new warnings.
- Run `zsh -n` on every modified Zsh file when Zsh is available; report when it is skipped.
- For Zsh widget or vi-mode binding changes, inspect affected `viins` and `vicmd` entries with
  `bindkey -M` after startup, then exercise the widget in a terminal.
- Parse modified PowerShell files with PowerShell 7 and check formatting through the configured
  dprint PowerShell formatter when its dependencies are available; report unavailable checks.
- For PowerShell naming or parameter changes, run targeted PSScriptAnalyzer checks such as
  `PSUseApprovedVerbs`, `PSUseSingularNouns`, `PSAvoidUsingCmdletAliases`, and `PSReservedParams`.
  The repository formatter settings enable formatting rules only. Also check alias resolution, named
  and retained positional arguments, argument forwarding, and affected profile callers.
- Run `git diff --check` and scan modified text for lines longer than 100 columns.
- Exercise optional-command branches and compare generated strings when changing shell
  initialization, fzf previews, bindings, or reload actions.
- Exercise both matching and non-matching platform branches when changing conditional modules.
- Review the final diff and confirm every changed line belongs to the requested task.
