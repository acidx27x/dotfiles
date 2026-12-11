# ~/.config/zsh/conf.d/01-mise.zsh
# Make managed CLI tools available before other modules use them.

_mise_activate_shims() {
  emulate -L zsh

  local entry defaults=${_mise_default_path-$PATH}
  local brew_paths=${HOMEBREW_PERSONAL_PATHS:-${_homebrew_shared_paths:-}}
  local -i last_priority=0 index
  local -a priority

  # A local hook can reorder or remove directories after Homebrew startup.
  for entry in "${(@s/:/)brew_paths}"; do
    [[ -n $entry ]] || continue
    index=${path[(Ie)$entry]}
    ((index > last_priority)) && last_priority=index
  done
  if ((! last_priority)); then
    last_priority=$#path
    # Leave appended local paths in place. Only protect entries before the first default.
    for entry in "${(@s/:/)defaults}"; do
      index=${path[(ie)$entry]}
      if ((index <= $#path)); then
        last_priority=index-1
        break
      fi
    done
  fi

  ((last_priority)) && priority=("${(@)path[1,last_priority]}")
  shell-init mise activate zsh --shims || return
  (($#priority)) || return 0
  path-prepend "${priority[@]}"
}

if has-cmd mise && ! _mise_activate_shims; then
  print -u2 -- "WARNING, ${${(%):-%x}:t}: mise initialization failed."
fi
unset _mise_default_path
unfunction _mise_activate_shims
