# ~/.config/bash/conf.d/00-paths.bash
# Executable paths for login and interactive shells.

path-prepend "$HOME/.local/bin"
path-prepend "$RUST_HOME/bin" "$CARGO_HOME/bin"

if [[ $- == *i* ]]; then
  source-if-exists "$(current-file-dir)/local_paths.bash" || true
else
  _mise_shims_dir=${MISE_SHIMS_DIR:-${MISE_DATA_DIR:-$XDG_DATA_HOME/mise}/shims}
  case $_mise_shims_dir in
    \~ | \~/*) _mise_shims_dir="$HOME${_mise_shims_dir#\~}" ;;
  esac
  [[ "$_mise_shims_dir" == /* ]] && path-prepend "$_mise_shims_dir"
  unset _mise_shims_dir
  # Keep inherited shared selections ahead of the default login paths.
  if declare -F _homebrew_shared_startup >/dev/null; then
    _homebrew_shared_startup
  fi
fi
