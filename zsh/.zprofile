# ~/.zprofile: Zsh login-shell configuration.

_zsh_config_dir="${XDG_CONFIG_HOME:-$HOME/.config}/zsh"

if [[ -r "$_zsh_config_dir/homebrew.zsh" ]]; then
  source "$_zsh_config_dir/homebrew.zsh" || {
    print -u2 -- "WARNING, ${${(%):-%x}:t}: Homebrew initialization failed."
  }
fi

if [[ ! -o interactive ]]; then
  source-if-exists "$_zsh_config_dir/conf.d/00-paths.zsh" || true
fi

unset _zsh_config_dir
