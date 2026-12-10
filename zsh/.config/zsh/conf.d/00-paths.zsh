# ~/.config/zsh/conf.d/00-paths.zsh
# Add paths for user tools.

path-prepend "$HOME/.local/bin"
path-prepend "$RUST_HOME/bin" "$CARGO_HOME/bin"

if [[ -o interactive ]]; then
  # User defined paths
  source-if-exists "$(current-file-dir)/local_paths.zsh" || true
else
  _mise_shims_dir=${MISE_SHIMS_DIR:-${MISE_DATA_DIR:-$XDG_DATA_HOME/mise}/shims}
  case $_mise_shims_dir in
    \~ | \~/*) _mise_shims_dir="$HOME${_mise_shims_dir#\~}" ;;
  esac
  [[ $_mise_shims_dir == /* ]] && path-prepend "$_mise_shims_dir"
  unset _mise_shims_dir
fi
