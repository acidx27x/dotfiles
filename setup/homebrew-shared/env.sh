# shellcheck shell=bash
# $prefix/etc/homebrew-shared/env.sh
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
  local remaining=$1: prefix=$2 result='' separator='' entry physical physical_prefix
  physical_prefix=$(_homebrew_shared_physical_path "$prefix" 2>/dev/null) || physical_prefix=''
  while [[ -n $remaining ]]; do
    entry=${remaining%%:*}
    remaining=${remaining#*:}
    [[ $entry != "$prefix" && $entry != "$prefix/"* ]] || continue
    if [[ -n $entry && -d $entry ]] &&
      physical=$(_homebrew_shared_physical_path "$entry" 2>/dev/null); then
      [[ -z $physical_prefix || $physical != "$physical_prefix"* ]] || continue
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

# Keep shell-local compiler settings local, even while the selected drivers are exported.
_homebrew_shared_exported() {
  case $(typeset -p "$1") in
    'declare -x '* | 'export '*) return 0 ;;
    *) return 1 ;;
  esac
}

_homebrew_shared_clear() {
  local prefix=$1
  if [[ ${PATH+x} ]]; then
    PATH=$(_homebrew_shared_filter_path "$PATH" "$prefix")
    export PATH
  fi
  if [[ ${FPATH+x} ]]; then
    FPATH=$(_homebrew_shared_filter_path "$FPATH" "$prefix")
  fi
  if [[ ${INFOPATH+x} ]]; then
    INFOPATH=$(_homebrew_shared_filter_path "$INFOPATH" "$prefix")
    [[ -n $INFOPATH ]] || unset INFOPATH
  fi
  if [[ ${HOMEBREW_SHARED_SAVED_MANPATH+x} ]]; then
    export MANPATH="$HOMEBREW_SHARED_SAVED_MANPATH"
    unset HOMEBREW_SHARED_SAVED_MANPATH
  fi
  if [[ -n ${MANPATH:-} ]]; then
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
  if [[ -n ${HOMEBREW_SHARED_TOOLCHAIN:-} ]]; then
    unset CC CXX
    if [[ ${HOMEBREW_SHARED_SAVED_CC+x} ]]; then
      CC=$HOMEBREW_SHARED_SAVED_CC
      if _homebrew_shared_exported HOMEBREW_SHARED_SAVED_CC; then export CC; fi
    fi
    if [[ ${HOMEBREW_SHARED_SAVED_CXX+x} ]]; then
      CXX=$HOMEBREW_SHARED_SAVED_CXX
      if _homebrew_shared_exported HOMEBREW_SHARED_SAVED_CXX; then export CXX; fi
    fi
  fi
  unset HOMEBREW_SHARED_SAVED_CC HOMEBREW_SHARED_SAVED_CXX HOMEBREW_SHARED_TOOLCHAIN
  unset HOMEBREW_PERSONAL_BREW_FILE
  unset HOMEBREW_SHARED_MODE HOMEBREW_SHARED_FORMULAE _homebrew_shared_paths
}

_homebrew_shared_available() {
  case $2 in
    '' | .* | *[!A-Za-z0-9@._+-]*) return 1 ;;
  esac
  [[ -d $1/opt/$2/bin || -d $1/opt/$2/sbin ]]
}

# GCC installs versioned driver pairs. Ignore helpers such as gcc-ar-16.
_homebrew_shared_gcc_major() (
  local compiler major newest=0
  if [[ -n ${ZSH_VERSION:-} ]]; then
    emulate -L zsh
    setopt NULL_GLOB
  else
    shopt -u failglob
  fi
  for compiler in "$1"/gcc-[0-9]*; do
    major=${compiler##*/gcc-}
    [[ $major != *[!0-9]* && -x $compiler && -x $1/g++-$major ]] || continue
    if ((10#$major > newest)); then
      newest=$major
    fi
  done
  ((newest)) || return 1
  printf '%s\n' "$newest"
)

# Validate the complete profile before changing the caller's environment.
_homebrew_shared_select() {
  local prefix=$1 profile=$2 requested=${3:-} removed=${4:-}
  local remaining="$requested:${HOMEBREW_SHARED_FORMULAE:-}:" name directory paths='' names=''
  local cc cxx major required tool
  if [[ -n $profile ]]; then
    directory="$prefix/opt/$profile/bin"
    case $profile in
      gcc)
        if ! major=$(_homebrew_shared_gcc_major "$directory"); then
          printf 'Shared gcc toolchain requires gcc-N and g++-N in %s.\n' "$directory" >&2
          return 1
        fi
        cc="$directory/gcc-$major"
        cxx="$directory/g++-$major"
        required=binutils
        ;;
      llvm)
        cc="$directory/clang"
        cxx="$directory/clang++"
        required=lld
        ;;
      *) return 1 ;;
    esac
    paths=$directory
    if [[ $OSTYPE == linux* ]]; then
      directory="$prefix/opt/$required/bin"
      paths="$paths:$directory"
      if [[ $required == binutils ]]; then
        set -- "$directory/as" "$directory/ld"
      else
        set -- "$directory/ld.lld"
      fi
    else
      set --
    fi
    for tool in "$cc" "$cxx" "$@"; do
      if [[ ! -f $tool || ! -x $tool ]]; then
        printf 'Shared %s toolchain requires %s. Ask the administrator to check the installation.\n' \
          "$profile" "$tool" >&2
        return 1
      fi
    done
  fi

  while [[ -n $remaining ]]; do
    name=${remaining%%:*}
    remaining=${remaining#*:}
    [[ $name != "$removed" && :$names: != *:"$name":* ]] || continue
    _homebrew_shared_available "$prefix" "$name" || continue
    for directory in "$prefix/opt/$name/bin" "$prefix/opt/$name/sbin"; do
      [[ -d $directory && :$paths: != *:"$directory":* ]] || continue
      paths="${paths:+$paths:}$directory"
    done
    names="${names:+$names:}$name"
  done

  _homebrew_shared_clear "$prefix"
  [[ -n $paths ]] || return 0
  _homebrew_shared_save_personal "$prefix"
  unset HOMEBREW_BREW_FILE HOMEBREW_PREFIX
  if [[ -n $profile ]]; then
    if [[ ${CC+x} ]]; then
      HOMEBREW_SHARED_SAVED_CC=$CC
      if _homebrew_shared_exported CC; then export HOMEBREW_SHARED_SAVED_CC; fi
    fi
    if [[ ${CXX+x} ]]; then
      HOMEBREW_SHARED_SAVED_CXX=$CXX
      if _homebrew_shared_exported CXX; then export HOMEBREW_SHARED_SAVED_CXX; fi
    fi
    export CC="$cc" CXX="$cxx" HOMEBREW_SHARED_TOOLCHAIN="$profile"
  fi
  _homebrew_shared_paths=$paths
  export PATH="$paths${PATH:+:$PATH}" HOMEBREW_SHARED_FORMULAE="$names"
  export HOMEBREW_SHARED_MODE=selected
}

# A login shell or path helper may have reordered or replaced the inherited PATH.
_homebrew_shared_restore() {
  local prefix=$1 kept
  if [[ ! -x $prefix/bin/brew ]]; then
    _homebrew_shared_clear "$prefix"
    return
  fi
  if [[ ${HOMEBREW_SHARED_MODE:-} == selected ]]; then
    _homebrew_shared_select "$prefix" "${HOMEBREW_SHARED_TOOLCHAIN:-}" ||
      _homebrew_shared_select "$prefix" ''
    return
  fi
  _homebrew_shared_save_personal "$prefix"
  export HOMEBREW_PREFIX="$prefix" HOMEBREW_BREW_FILE="$prefix/bin/brew"
  kept=$(_homebrew_shared_filter_path "${PATH:-}" "$prefix")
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
}

_homebrew_shared_list() (
  local prefix=$1 directory name state tool
  if [[ -n ${ZSH_VERSION:-} ]]; then
    emulate -L zsh
    setopt NULL_GLOB
  else
    shopt -u failglob
  fi
  for directory in "$prefix"/opt/*; do
    name=${directory##*/}
    _homebrew_shared_available "$prefix" "$name" || continue
    state=available
    if [[ ${HOMEBREW_SHARED_MODE:-} == selected &&
      (:$PATH: == *:"$directory/bin":* || :$PATH: == *:"$directory/sbin":*) ]]; then
      state=selected
    elif [[ ${HOMEBREW_SHARED_MODE:-} == full ]]; then
      for tool in "$directory"/bin/* "$directory"/sbin/*; do
        if [[ -f $tool && -x $tool && $tool -ef $prefix/${tool#"$directory/"} ]]; then
          state=full
          break
        fi
      done
    fi
    printf '%s\t%s\t%s\n' "$name" "$directory" "$state"
  done
)

_homebrew_shared_unknown_tool() {
  printf "%s: Unknown shared formula '%s'. %s\n" "$1" "$2" \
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

  local prefix brew_owner brew_home action=$1 name requested='' init result
  local profile=${HOMEBREW_SHARED_TOOLCHAIN:-}
  shift
  case $action:$# in
    list:0 | full:0 | clear:0 | remove:1 | owner:*) ;;
    add:0)
      printf 'Usage: %s FORMULA...\n' "$function_name" >&2
      return 2
      ;;
    add:*) ;;
    toolchain:*)
      if [[ $# != 1 || ($1 != gcc && $1 != llvm) ]]; then
        printf 'Usage: %s gcc|llvm\n' "$function_name" >&2
        return 2
      fi
      ;;
    run:*)
      if [[ $# -lt 3 || ($1 != gcc && $1 != llvm) || $2 != -- ]]; then
        printf 'Usage: %s gcc|llvm -- COMMAND [ARG...]\n' "$function_name" >&2
        return 2
      fi
      ;;
    *)
      if [[ $action == remove ]]; then
        printf 'Usage: %s FORMULA\n' "$function_name" >&2
      else
        printf 'Usage: %s\n' "$function_name" >&2
      fi
      return 2
      ;;
  esac

  case ${OSTYPE:-} in
    darwin*)
      prefix="/opt/homebrew"
      brew_owner=macbrew
      brew_home=/Users/macbrew
      ;;
    linux*)
      prefix="/home/linuxbrew/.linuxbrew"
      brew_owner=linuxbrew
      brew_home=/home/linuxbrew
      ;;
    *)
      printf '%s: Shared Homebrew is available on Linux and Apple Silicon macOS.\n' \
        "$function_name" >&2
      return 1
      ;;
  esac
  if [[ $action != clear &&
    (! -r $prefix/etc/homebrew-shared/env.sh || ! -x $prefix/bin/brew) ]]; then
    printf '%s: Shared Homebrew is incomplete at %s. %s\n' "$function_name" "$prefix" \
      'Ask the administrator to run `sudo ./setup/homebrew-shared/manage.sh apply`.' >&2
    return 1
  fi

  if [[ $action == owner ]]; then
    sudo -u "$brew_owner" /usr/bin/env -i HOME="$brew_home" USER="$brew_owner" \
      LOGNAME="$brew_owner" PATH=/usr/bin:/bin:/usr/sbin:/sbin HOMEBREW_NO_SUDO=1 \
      HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_INSTALL_CLEANUP=1 \
      /bin/bash -c 'cd /usr && exec "$@"' -- "$prefix/bin/brew" "$@"
    return
  fi

  if [[ $action != clear && $action != list && $action != remove ]] &&
    [[ -n ${HOMEBREW_PERSONAL_ACTIVE:-} ||
      (-n ${HOMEBREW_PREFIX:-} && -n ${HOMEBREW_CELLAR:-} && -n ${HOMEBREW_REPOSITORY:-} &&
      ${HOMEBREW_SHARED_MODE:-} != full && $HOMEBREW_PREFIX != "$prefix" &&
      ! $HOMEBREW_PREFIX -ef $prefix) ]]; then
    printf '%s: Personal Homebrew is active at %s. Run `homebrew-path-remove` first.\n' \
      "$function_name" "${HOMEBREW_PERSONAL_ACTIVE:-$HOMEBREW_PREFIX}" >&2
    return 1
  fi

  case $action in
    list) _homebrew_shared_list "$prefix" ;;
    toolchain | run) _homebrew_shared_select "$prefix" "$1" ;;
    add)
      for name in "$@"; do
        if ! _homebrew_shared_available "$prefix" "$name"; then
          _homebrew_shared_unknown_tool "$function_name" "$name"
          return
        fi
        requested="${requested:+$requested:}$name"
      done
      _homebrew_shared_select "$prefix" "$profile" "$requested"
      ;;
    remove)
      case $1 in
        '' | .* | *[!A-Za-z0-9@._+-]*)
          printf 'Usage: %s FORMULA\n' "$function_name" >&2
          return 2
          ;;
      esac
      if [[ ${HOMEBREW_SHARED_MODE:-} == full ]]; then
        printf '%s: Full shared Homebrew is active. Run `homebrew-shared-path-remove` first.\n' \
          "$function_name" >&2
        return 1
      fi
      if ! _homebrew_shared_available "$prefix" "$1" &&
        [[ :${HOMEBREW_SHARED_FORMULAE:-}: != *:"$1":* ]]; then
        _homebrew_shared_unknown_tool "$function_name" "$1"
        return
      fi
      if [[ ${HOMEBREW_SHARED_MODE:-} == selected ]]; then
        _homebrew_shared_select "$prefix" "$profile" '' "$1"
      fi
      ;;
    clear) _homebrew_shared_clear "$prefix" ;;
    full)
      if [[ ${HOMEBREW_SHARED_MODE:-} == full ]]; then
        _homebrew_shared_restore "$prefix"
        return
      fi
      # Check shellenv before clearing a working selection. Brew emits nothing if already first.
      if init=$(PATH=$(_homebrew_shared_filter_path "$PATH" "$prefix") \
        "$prefix/bin/brew" shellenv "$shell_name") && (
        unset HOMEBREW_PREFIX
        eval "$init" >/dev/null && [[ ${HOMEBREW_PREFIX:-} == "$prefix" ]]
      ); then
        _homebrew_shared_clear "$prefix"
        _homebrew_shared_save_personal "$prefix"
        if [[ -n ${MANPATH:-} ]]; then
          export HOMEBREW_SHARED_SAVED_MANPATH="$MANPATH"
        fi
        eval "$init"
        export HOMEBREW_SHARED_MODE=full HOMEBREW_BREW_FILE="$prefix/bin/brew"
        _homebrew_shared_paths="$prefix/bin:$prefix/sbin"
      else
        result=$?
        printf '%s: %s/bin/brew shellenv failed. %s\n' "$function_name" "$prefix" \
          'Ask the administrator to run `sudo ./setup/homebrew-shared/manage.sh check`.' >&2
        return "$result"
      fi
      ;;
  esac
}

owner_brew() { _homebrew_shared_dispatch owner "$@"; }
homebrew-shared-path-prepend() { _homebrew_shared_dispatch full "$@"; }
homebrew-shared-path-remove() { _homebrew_shared_dispatch clear "$@"; }
homebrew-shared-tool-list() { _homebrew_shared_dispatch list "$@"; }
homebrew-shared-tool-path-prepend() { _homebrew_shared_dispatch add "$@"; }
homebrew-shared-tool-path-remove() { _homebrew_shared_dispatch remove "$@"; }
homebrew-shared-toolchain() { _homebrew_shared_dispatch toolchain "$@"; }
homebrew-shared-run() (
  _homebrew_shared_dispatch run "$@" || exit
  shift 2
  "$@"
)
