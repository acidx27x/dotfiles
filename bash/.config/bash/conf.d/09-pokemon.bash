# ~/.config/bash/conf.d/09-pokemon.bash
# Installation: dotfiles/mise/README.md

[[ -t 1 ]] || return 0

if ! has-cmd pokemon-colorscripts; then
  return 0
fi

pokemon-colorscripts -r
