# shellcheck shell=bash
# /etc/homebrew-shared/env.sh
# Source in Bash or Zsh to make the shared Homebrew tools available on demand.

_brew_tools_update_path() {
  local result=$1 tree=$2
  local remaining='' entry directory separator=''
  shift 2

  [[ -z ${PATH+x} ]] || remaining=$PATH:
  [[ -z $result ]] || separator=:

  while [[ -n $remaining ]]; do
    entry=${remaining%%:*}
    remaining=${remaining#*:}
    if [[ -n $tree && $entry == "$tree/"* ]]; then
      continue
    fi
    for directory in "$@"; do
      [[ ${entry%/} != "$directory" ]] || continue 2
    done
    result+="$separator$entry"
    separator=:
  done
  export PATH="$result"
}

brew-tools() {
  local shell_name=bash
  if [[ -n ${ZSH_VERSION:-} ]]; then
    emulate -L zsh
    shell_name=zsh
  fi

  local prefix tools="/etc/homebrew-shared/tools"
  local action=${1:-} name directory executable state resolved selected='' init
  local -a remove_paths
  case ${OSTYPE:-} in
    darwin*) prefix="/opt/homebrew" ;;
    linux*) prefix="/home/linuxbrew/.linuxbrew" ;;
    *)
      printf 'brew-tools: unsupported host\n' >&2
      return 1
      ;;
  esac

  case "$action:$#" in
    list:1 | full:1 | remove:2) ;;
    use:*) [[ $# -ge 2 ]] || action= ;;
    *) action= ;;
  esac
  if [[ -z $action ]]; then
    printf 'Usage: brew-tools list | use COMMAND... | remove COMMAND | full\n' >&2
    return 2
  fi
  shift

  case $action in
    list)
      (
        if [[ $shell_name == zsh ]]; then
          unsetopt NOMATCH
        else
          shopt -u failglob
        fi
        for directory in "$tools"/*; do
          name=${directory##*/}
          executable="$directory/$name"
          [[ -f $executable && -x $executable ]] || continue
          state=available
          case ":${PATH-}:" in
            *:"$directory":* | *:"$directory/":*) state=selected ;;
            *)
              resolved=$(command -v -- "$name") || resolved=
              case $resolved in
                "$prefix/bin/$name" | "$prefix/sbin/$name") state=full ;;
              esac
              ;;
          esac
          printf '%s\t%s\t%s\n' "$name" "$executable" "$state"
        done
      )
      ;;
    use)
      remove_paths=("$prefix/bin" "$prefix/sbin")
      for name in "$@"; do
        directory="$tools/$name"
        executable="$directory/$name"
        case $name in
          '' | . | .. | */* | *:*) executable= ;;
        esac
        if [[ ! -f $executable || ! -x $executable ]]; then
          printf 'brew-tools: unavailable command: %s\n' "$name" >&2
          continue
        fi
        [[ :$selected: != *:"$directory":* ]] || continue
        selected="${selected:+$selected:}$directory"
        remove_paths+=("$directory")
      done
      _brew_tools_update_path "$selected" '' "${remove_paths[@]}"
      if [[ ${HOMEBREW_PREFIX:-} == "$prefix" ]]; then
        unset HOMEBREW_PREFIX HOMEBREW_CELLAR HOMEBREW_REPOSITORY
      fi
      if [[ ${HOMEBREW_BREW_FILE:-} == "$prefix/bin/brew" ]]; then
        unset HOMEBREW_BREW_FILE
      fi
      export HOMEBREW_SHARED_MODE=selected
      hash -r
      ;;
    remove)
      if [[ ${HOMEBREW_SHARED_MODE:-} == full || ${HOMEBREW_PREFIX:-} == "$prefix" ]]; then
        printf 'brew-tools: remove is available only in selected mode\n' >&2
        return 1
      fi
      case $1 in
        '' | . | .. | */* | *:*)
          printf 'Usage: brew-tools remove COMMAND\n' >&2
          return 2
          ;;
      esac
      _brew_tools_update_path '' '' "$tools/$1"
      hash -r
      ;;
    full)
      if [[ ! -x $prefix/bin/brew ]]; then
        printf 'brew-tools: brew is unavailable at %s/bin/brew\n' "$prefix" >&2
        return 127
      fi
      if [[ ${HOMEBREW_SHARED_MODE:-} == full &&
        ${PATH-}: == "$prefix/bin:$prefix/sbin:"* ]]; then
        return 0
      fi
      # Query with the shared paths removed so shellenv emits the complete environment.
      init=$(
        _brew_tools_update_path '' "$tools" "$prefix/bin" "$prefix/sbin"
        "$prefix/bin/brew" shellenv "$shell_name"
      ) || return
      _brew_tools_update_path '' "$tools" "$prefix/bin" "$prefix/sbin"
      eval "$init" || return
      export HOMEBREW_SHARED_MODE=full
      hash -r
      ;;
  esac
}
