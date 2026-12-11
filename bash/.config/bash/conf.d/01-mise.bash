# ~/.config/bash/conf.d/01-mise.bash
# Make managed CLI tools available before other modules use them.

_mise_activate_shims() {
  local priority_path=":$PATH:" anchor='' entry defaults
  local brew_paths=${HOMEBREW_PERSONAL_PATHS:-${_homebrew_shared_paths:-}}
  local -a priority directories

  # A local hook can reorder or remove directories after Homebrew startup.
  if [[ -n $brew_paths ]]; then
    IFS=: read -r -a directories <<<"$PATH"
    for entry in "${directories[@]}"; do
      if [[ -n $entry && :$brew_paths: == *":$entry:"* ]]; then
        anchor=$entry
      fi
    done
  fi
  if [[ -n $anchor ]]; then
    priority_path=${priority_path%%":$anchor:"*}:"$anchor":
  else
    # Leave appended local paths in place. Only protect entries before the first default.
    defaults=${_mise_default_path-$PATH}:
    while [[ -n $defaults ]]; do
      entry=${defaults%%:*}
      defaults=${defaults#*:}
      if [[ $priority_path == *":$entry:"* ]]; then
        priority_path=${priority_path%%":$entry:"*}:
        break
      fi
    done
  fi

  shell-init mise activate bash --shims || return
  priority_path=${priority_path#:}
  priority_path=${priority_path%:}
  [[ -n $priority_path ]] || return 0
  IFS=: read -r -a priority <<<"$priority_path"
  path-prepend "${priority[@]}"
}

if has-cmd mise && ! _mise_activate_shims; then
  printf 'WARNING, %s: mise initialization failed\n' "${BASH_SOURCE[0]##*/}" >&2
fi
unset _mise_default_path
unset -f _mise_activate_shims
