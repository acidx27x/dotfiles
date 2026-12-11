# ~/.zprofile: Zsh login-shell configuration.

# The interactive setup in .zshrc handles login shells with a terminal.
[[ -o interactive ]] && return 0

_zsh_config_dir="${XDG_CONFIG_HOME:-$HOME/.config}/zsh"

if [[ -r "$_zsh_config_dir/homebrew.zsh" ]]; then
  source "$_zsh_config_dir/homebrew.zsh"
fi

source-if-exists "$_zsh_config_dir/conf.d/00-paths.zsh" || true

unset _zsh_config_dir
