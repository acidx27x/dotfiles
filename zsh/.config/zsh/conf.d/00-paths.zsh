# ~/.config/zsh/conf.d/00-paths.zsh
# Add paths for user tools.

path-prepend "$HOME/.local/bin"
path-prepend "$RUST_HOME/bin" "$CARGO_HOME/bin"

if [[ ! -o interactive ]]; then
  _mise_shims_dir=${MISE_SHIMS_DIR:-${MISE_DATA_DIR:-$XDG_DATA_HOME/mise}/shims}
  case $_mise_shims_dir in
    \~ | \~/*) _mise_shims_dir="$HOME${_mise_shims_dir#\~}" ;;
  esac
  [[ $_mise_shims_dir == /* ]] && path-prepend "$_mise_shims_dir"
  unset _mise_shims_dir
fi

# Preserve inherited Homebrew selections ahead of these tracked paths.
if ((${+functions[_homebrew_shared_startup]})); then
  _homebrew_shared_startup
fi

# OrbStack installs its shell integration on macOS.
if [[ $OSTYPE == darwin* && (-o interactive || -o login) ]]; then
  source-if-exists "$HOME/.orbstack/shell/init.zsh" || true
fi

if [[ -o interactive ]]; then
  _mise_default_path=$PATH
  source-if-exists "${${(%):-%x}:h}/local_paths.zsh" || true
fi
