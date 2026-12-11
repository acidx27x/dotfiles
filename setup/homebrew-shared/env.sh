# shellcheck shell=bash
# /etc/homebrew-shared/env.sh
# Source in Bash or Zsh to make the shared Homebrew tools available on demand.

# Diagnostics include literal commands for the user to run.
# shellcheck disable=SC2016

# Used in command substitutions to keep the caller's working directory.
_homebrew_shared_physical_path() {
  local directory=$1
  [[ $directory == /* ]] || directory=./$directory
  if [[ -n ${ZSH_VERSION:-} ]]; then
    builtin cd -q -P -- "$directory" || return
  else
    builtin cd -P -- "$directory" || return
  fi
  directory=$PWD
  if [[ $directory == //* && $directory -ef ${directory#/} ]]; then
    directory=${directory#/}
  fi
  printf '%s/' "${directory%/}"
}

_homebrew_shared_filter_path() {
  local remaining=$1: result='' separator='' entry directory physical
  shift
  local physical_prefix physical_tools=''
  physical_prefix=$(_homebrew_shared_physical_path "$1" 2>/dev/null) || physical_prefix=''
  if (($# > 1)); then
    physical_tools=$(_homebrew_shared_physical_path "$2" 2>/dev/null) || physical_tools=''
  fi
  while [[ -n $remaining ]]; do
    entry=${remaining%%:*}
    remaining=${remaining#*:}
    for directory in "$@"; do
      [[ $entry != "$directory" && $entry != "$directory/"* ]] || continue 2
    done
    if [[ -n $entry && -d $entry ]] &&
      physical=$(_homebrew_shared_physical_path "$entry" 2>/dev/null); then
      [[ -z $physical_prefix || $physical != "$physical_prefix"* ]] || continue
      [[ -z $physical_tools || $physical != "$physical_tools"* ]] || continue
    fi
    result+="$separator$entry"
    separator=:
  done
  printf '%s' "$result"
}

_homebrew_shared_save_personal() {
  local prefix=$1 personal=${HOMEBREW_BREW_FILE:-}
  if [[ $personal == "$prefix/"* || $personal -ef $prefix/bin/brew ||
    $personal -ef $prefix/Homebrew/bin/brew ]]; then
    personal=''
  fi
  if [[ -z $personal && -n ${HOMEBREW_PREFIX:-} &&
    $HOMEBREW_PREFIX != "$prefix" && ! $HOMEBREW_PREFIX -ef $prefix ]]; then
    personal="${HOMEBREW_PREFIX%/}/bin/brew"
  fi
  if [[ -n $personal ]]; then
    export HOMEBREW_PERSONAL_BREW_FILE="$personal"
  fi
}

_homebrew_shared_clear() {
  local prefix=$1 tools=$2
  if [[ ${PATH+x} ]]; then
    PATH=$(_homebrew_shared_filter_path "$PATH" "$prefix" "$tools")
    export PATH
  fi
  if [[ ${FPATH+x} ]]; then
    FPATH=$(_homebrew_shared_filter_path "$FPATH" "$prefix")
  fi
  if [[ ${INFOPATH+x} ]]; then
    INFOPATH=$(_homebrew_shared_filter_path "$INFOPATH" "$prefix")
    [[ -n $INFOPATH ]] || unset INFOPATH
  fi
  if [[ ${MANPATH+x} ]]; then
    MANPATH=$(_homebrew_shared_filter_path "$MANPATH" "$prefix")
    [[ -n $MANPATH ]] || unset MANPATH
  fi
  if [[ ${HOMEBREW_SHARED_MODE:-} == full ||
    ${HOMEBREW_PREFIX:-} == "$prefix" || ${HOMEBREW_PREFIX:-} -ef $prefix ]]; then
    unset HOMEBREW_PREFIX HOMEBREW_CELLAR HOMEBREW_REPOSITORY
  fi
  if [[ ${HOMEBREW_BREW_FILE:-} == "$prefix/"* ||
    ${HOMEBREW_BREW_FILE:-} -ef $prefix/bin/brew ||
    ${HOMEBREW_BREW_FILE:-} -ef $prefix/Homebrew/bin/brew ]]; then
    unset HOMEBREW_BREW_FILE
  fi
  if [[ -z ${HOMEBREW_BREW_FILE:-} && -n ${HOMEBREW_PERSONAL_BREW_FILE:-} ]]; then
    export HOMEBREW_BREW_FILE="$HOMEBREW_PERSONAL_BREW_FILE"
  fi
  unset HOMEBREW_PERSONAL_BREW_FILE
  unset HOMEBREW_SHARED_MODE HOMEBREW_SHARED_COMMANDS _homebrew_shared_paths
  hash -r
}

_homebrew_shared_available() {
  case $2 in
    '' | . | .. | */* | *:*) return 1 ;;
  esac
  [[ -f $1/$2/$2 && -x $1/$2/$2 ]]
}

_homebrew_shared_select() {
  local prefix=$1 tools=$2 requested=$3 removed=${4:-}
  local remaining="$requested:${HOMEBREW_SHARED_COMMANDS:-}:" name paths='' names=''
  while [[ -n $remaining ]]; do
    name=${remaining%%:*}
    remaining=${remaining#*:}
    [[ $name != "$removed" && :$names: != *:"$name":* ]] || continue
    _homebrew_shared_available "$tools" "$name" || continue
    paths="${paths:+$paths:}$tools/$name"
    names="${names:+$names:}$name"
  done

  _homebrew_shared_clear "$prefix" "$tools"
  if [[ -n $names ]]; then
    _homebrew_shared_save_personal "$prefix"
    unset HOMEBREW_BREW_FILE HOMEBREW_PREFIX
    _homebrew_shared_paths=$paths
    export PATH="$paths${PATH:+:$PATH}" HOMEBREW_SHARED_COMMANDS="$names"
    export HOMEBREW_SHARED_MODE=selected
  fi
  hash -r
}

_homebrew_shared_full_path() {
  local prefix=$1 tools=$2 kept
  _homebrew_shared_save_personal "$prefix"
  export HOMEBREW_PREFIX="$prefix" HOMEBREW_BREW_FILE="$prefix/bin/brew"
  kept=$(_homebrew_shared_filter_path "${PATH:-}" "$prefix" "$tools")
  _homebrew_shared_paths="$prefix/bin:$prefix/sbin"
  export PATH="$_homebrew_shared_paths${kept:+:$kept}"
  if [[ -n ${ZSH_VERSION:-} ]]; then
    case :${FPATH:-}: in
      *:"$prefix/share/zsh/site-functions":*) ;;
      *) export FPATH="$prefix/share/zsh/site-functions${FPATH:+:$FPATH}" ;;
    esac
  fi
  case :${INFOPATH:-}: in
    *:"$prefix/share/info":*) ;;
    *) export INFOPATH="$prefix/share/info:${INFOPATH:-}" ;;
  esac
  hash -r
}

_homebrew_shared_unknown_tool() {
  printf "%s: Unknown shared tool '%s'. %s\n" "$1" "$2" \
    'Run `homebrew-shared-tool-list` to see available names.' >&2
  return 1
}

_homebrew_shared_dispatch() {
  local function_name=${FUNCNAME[1]:-}
  local shell_name=bash
  if [[ -n ${ZSH_VERSION:-} ]]; then
    emulate -L zsh
    # shellcheck disable=SC2154
    function_name=${funcstack[2]}
    shell_name=zsh
  fi

  local prefix tools="/etc/homebrew-shared/tools"
  local action=$1 name directory state resolved requested='' init shellenv_code result
  shift
  case $action:$# in
    list:0 | full:0 | clear:0 | remove:1) ;;
    add:*)
      if (($# == 0)); then
        printf 'Usage: %s COMMAND...\n' "$function_name" >&2
        return 2
      fi
      ;;
    *)
      if [[ $action == remove ]]; then
        printf 'Usage: %s COMMAND\n' "$function_name" >&2
      else
        printf 'Usage: %s\n' "$function_name" >&2
      fi
      return 2
      ;;
  esac

  case ${OSTYPE:-} in
    darwin*) prefix="/opt/homebrew" ;;
    linux*) prefix="/home/linuxbrew/.linuxbrew" ;;
    *)
      printf '%s: Shared Homebrew is available on Linux and Apple Silicon macOS.\n' \
        "$function_name" >&2
      return 1
      ;;
  esac
  if [[ $action != clear && (! -r "/etc/homebrew-shared/env.sh" ||
    ! -x $prefix/bin/brew || ! -d $tools) ]]; then
    printf '%s: Shared Homebrew is incomplete at %s. %s\n' "$function_name" "$prefix" \
      'Ask the administrator to run `sudo ./setup/homebrew-shared/manage.sh apply`.' >&2
    return 1
  fi

  if [[ $action == full || $action == add ]] &&
    [[ -n ${HOMEBREW_PERSONAL_ACTIVE:-} ||
      (-n ${HOMEBREW_PREFIX:-} && -n ${HOMEBREW_CELLAR:-} && -n ${HOMEBREW_REPOSITORY:-} &&
      ${HOMEBREW_SHARED_MODE:-} != full && $HOMEBREW_PREFIX != "$prefix" &&
      ! $HOMEBREW_PREFIX -ef $prefix) ]]; then
    printf '%s: Personal Homebrew is active at %s. Run `homebrew-path-remove` first.\n' \
      "$function_name" "${HOMEBREW_PERSONAL_ACTIVE:-$HOMEBREW_PREFIX}" >&2
    return 1
  fi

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
          _homebrew_shared_available "$tools" "$name" || continue
          state=available
          if [[ :${HOMEBREW_SHARED_COMMANDS:-}: == *:"$name":* ]]; then
            state=selected
          elif [[ ${HOMEBREW_SHARED_MODE:-} == full ]]; then
            resolved=$(command -v -- "$name") || resolved=''
            if [[ -n $resolved && $resolved -ef $directory/$name ]]; then
              state=full
            fi
          fi
          printf '%s\t%s\t%s\n' "$name" "$directory/$name" "$state"
        done
      )
      ;;
    add)
      for name in "$@"; do
        if ! _homebrew_shared_available "$tools" "$name"; then
          _homebrew_shared_unknown_tool "$function_name" "$name"
          return
        fi
        requested="${requested:+$requested:}$name"
      done
      _homebrew_shared_select "$prefix" "$tools" "$requested"
      ;;
    remove)
      case $1 in
        '' | . | .. | */* | *:*)
          printf 'Usage: %s COMMAND\n' "$function_name" >&2
          return 2
          ;;
      esac
      if [[ ${HOMEBREW_SHARED_MODE:-} == full ]]; then
        printf '%s: Full shared Homebrew is active. Run `homebrew-shared-path-remove` first.\n' \
          "$function_name" >&2
        return 1
      fi
      if ! _homebrew_shared_available "$tools" "$1" &&
        [[ :${HOMEBREW_SHARED_COMMANDS:-}: != *:"$1":* ]]; then
        _homebrew_shared_unknown_tool "$function_name" "$1"
        return
      fi
      if [[ ${HOMEBREW_SHARED_MODE:-} == selected ]]; then
        _homebrew_shared_select "$prefix" "$tools" '' "$1"
      fi
      ;;
    clear)
      _homebrew_shared_clear "$prefix" "$tools"
      ;;
    full)
      if [[ ${HOMEBREW_SHARED_MODE:-} == full ]]; then
        _homebrew_shared_full_path "$prefix" "$tools"
        return
      fi
      # Query with the shared paths removed so shellenv emits the complete environment.
      if init=$(
        _homebrew_shared_clear "$prefix" "$tools" || exit
        shellenv_code=$("$prefix/bin/brew" shellenv "$shell_name") || exit
        eval "$shellenv_code" >/dev/null || exit
        [[ ${HOMEBREW_PREFIX:-} == "$prefix" ]] || exit 1
        printf 'export HOMEBREW_PREFIX=%q HOMEBREW_CELLAR=%q HOMEBREW_REPOSITORY=%q\n' \
          "$HOMEBREW_PREFIX" "${HOMEBREW_CELLAR:-}" "${HOMEBREW_REPOSITORY:-}"
      ); then
        _homebrew_shared_clear "$prefix" "$tools"
        _homebrew_shared_save_personal "$prefix"
        eval "$init"
        export HOMEBREW_SHARED_MODE=full
        _homebrew_shared_full_path "$prefix" "$tools"
      else
        result=$?
        printf '%s: %s/bin/brew shellenv failed. %s\n' "$function_name" "$prefix" \
          'Ask the administrator to run `sudo ./setup/homebrew-shared/manage.sh check`.' >&2
        return "$result"
      fi
      ;;
  esac
}

homebrew-shared-path-prepend() { _homebrew_shared_dispatch full "$@"; }
homebrew-shared-path-remove() { _homebrew_shared_dispatch clear "$@"; }
homebrew-shared-tool-list() { _homebrew_shared_dispatch list "$@"; }
homebrew-shared-tool-path-prepend() { _homebrew_shared_dispatch add "$@"; }
homebrew-shared-tool-path-remove() { _homebrew_shared_dispatch remove "$@"; }
