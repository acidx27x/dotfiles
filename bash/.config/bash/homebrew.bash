# ~/.config/bash/homebrew.bash
# Homebrew / Linuxbrew initialization.

# Diagnostics include literal commands for the user to run.
# shellcheck disable=SC2016

# Prepend Homebrew's global bin directories to PATH.
homebrew-path-prepend() {
  local brew_prefix="${HOMEBREW_PREFIX:-}" managed_prefix

  if (($#)); then
    printf 'Usage: %s\n' "${FUNCNAME[0]}" >&2
    return 2
  fi
  if managed_prefix=$(_homebrew_managed_prefix); then
    _homebrew_personal_activate "$managed_prefix" "${FUNCNAME[0]}"
    return
  fi

  if [[ -z "$brew_prefix" && ${HOMEBREW_BREW_FILE:-} == */bin/brew ]]; then
    brew_prefix=${HOMEBREW_BREW_FILE%/bin/brew}
  fi

  if [[ -z "$brew_prefix" ]]; then
    printf '%s: Homebrew prefix is unknown. Set HOMEBREW_BREW_FILE to your Brew executable.\n' \
      "${FUNCNAME[0]}" >&2
    return 127
  fi

  if [[ ! -d "$brew_prefix/bin" ]]; then
    printf '%s: %s is missing. %s\n' "${FUNCNAME[0]}" "$brew_prefix/bin" \
      'Set HOMEBREW_BREW_FILE and HOMEBREW_PREFIX for your installation.' >&2
    return 1
  fi

  path-prepend "$brew_prefix/bin" "$brew_prefix/sbin"
  hash -r
}

# Remove Homebrew-managed directories from PATH.
homebrew-path-remove() {
  local brew_prefix="${HOMEBREW_PREFIX:-}"
  local entry
  local joined_path
  local -a brew_prefixes=(
    "/opt/homebrew"
    "/home/linuxbrew/.linuxbrew"
    "$HOME/.linuxbrew"
  )
  local -a kept_entries=()
  local -a path_entries=()

  if (($#)); then
    printf 'Usage: %s\n' "${FUNCNAME[0]}" >&2
    return 2
  fi
  _homebrew_personal_mode "${FUNCNAME[0]}" || return
  if [[ -z $brew_prefix && ${HOMEBREW_BREW_FILE:-} == */bin/brew ]]; then
    brew_prefix=${HOMEBREW_BREW_FILE%/bin/brew}
  fi
  if _homebrew_managed_prefix >/dev/null; then
    brew_prefix=${HOMEBREW_PERSONAL_ACTIVE:-$brew_prefix}
    if [[ -n $brew_prefix ]]; then
      _homebrew_remove_paths "$brew_prefix"
    fi
    unset HOMEBREW_PREFIX HOMEBREW_CELLAR HOMEBREW_REPOSITORY
    unset HOMEBREW_PERSONAL_ACTIVE HOMEBREW_PERSONAL_PATHS
    return 0
  fi

  if [[ -n $brew_prefix ]]; then
    brew_prefixes+=("$brew_prefix")
  fi

  IFS=: read -r -a path_entries <<<"${PATH-}"

  for entry in "${path_entries[@]}"; do
    for brew_prefix in "${brew_prefixes[@]}"; do
      if [[ "$entry" == "$brew_prefix" || "$entry" == "$brew_prefix"/* ]]; then
        continue 2
      fi
    done

    kept_entries+=("$entry")
  done

  joined_path=$(
    IFS=:
    printf '%s' "${kept_entries[*]}"
  )
  PATH="$joined_path"
  export PATH
  hash -r
}

# Prepend installed Homebrew formula bin directories to PATH.
homebrew-tool-path-prepend() {
  local formula
  local brew_prefix="${HOMEBREW_PREFIX:-}" brew_bin managed_prefix
  local formula_bin
  local -a formula_bins=()

  if (($# == 0)); then
    printf 'Usage: %s FORMULA...\n' "${FUNCNAME[0]}" >&2
    return 2
  fi

  for formula in "$@"; do
    if [[ -z $formula || $formula == */* || $formula == *:* || $formula == . || $formula == .. ]]; then
      printf 'Usage: %s FORMULA...\n' "${FUNCNAME[0]}" >&2
      return 2
    fi
  done

  if managed_prefix=$(_homebrew_managed_prefix); then
    _homebrew_personal_validate "$managed_prefix" "${FUNCNAME[0]}" || return
  elif [[ -z "$brew_prefix" && ${HOMEBREW_BREW_FILE:-} == */bin/brew ]]; then
    brew_prefix=${HOMEBREW_BREW_FILE%/bin/brew}
  fi

  if [[ -z "$brew_prefix" ]]; then
    printf '%s: Homebrew prefix is unknown. Run `homebrew-path-prepend` first.\n' \
      "${FUNCNAME[0]}" >&2
    return 127
  fi

  for formula in "$@"; do
    formula_bin="$brew_prefix/opt/$formula/bin"

    if [[ ! -d "$formula_bin" ]]; then
      printf '%s: %s is missing. Check `brew list` for the installed formula name and bin path.\n' \
        "${FUNCNAME[0]}" "$formula_bin" >&2
      return 1
    fi
    if [[ -n $managed_prefix ]]; then
      _homebrew_personal_directory "$managed_prefix" "$formula_bin" "${FUNCNAME[0]}" "$formula" ||
        return
    fi

    formula_bins+=("$formula_bin")
  done

  path-prepend "${formula_bins[@]}"
  if [[ -n $managed_prefix ]]; then
    _homebrew_personal_record "$brew_prefix" "$brew_bin" "${formula_bins[@]}"
  fi
  hash -r
}

# Used in command substitutions to keep the caller's working directory.
_homebrew_physical_directory() {
  local directory=$1
  [[ $directory == /* ]] || directory=./$directory
  builtin cd -P -- "$directory" || return
  directory=$PWD
  if [[ $directory == //* && $directory -ef ${directory#/} ]]; then
    directory=${directory#/}
  fi
  printf '%s/' "${directory%/}"
}

_homebrew_filter_path() {
  local remaining=$1: prefix=$2 physical_prefix directory
  local entry kept='' separator=''
  physical_prefix=$(_homebrew_physical_directory "$prefix" 2>/dev/null) || physical_prefix=''
  while [[ -n $remaining ]]; do
    entry=${remaining%%:*}
    remaining=${remaining#*:}
    [[ $entry != "$prefix" && $entry != "$prefix/"* ]] || continue
    if [[ -n $entry && -d $entry ]] &&
      directory=$(_homebrew_physical_directory "$entry" 2>/dev/null); then
      [[ -z $physical_prefix || $directory != "$physical_prefix"* ]] || continue
    fi
    kept+="$separator$entry"
    separator=:
  done
  printf '%s' "$kept"
}

_homebrew_remove_paths() {
  local variable value
  PATH=$(_homebrew_filter_path "${PATH:-}" "$1")
  for variable in INFOPATH MANPATH FPATH; do
    value=${!variable-}
    [[ -n $value ]] || continue
    value=$(_homebrew_filter_path "$value" "$1")
    if [[ -n $value ]]; then
      printf -v "$variable" '%s' "$value"
    else
      unset "$variable"
    fi
  done
  [[ $- != *h* ]] || hash -r
}

_homebrew_managed_prefix() {
  local prefix marker
  case ${OSTYPE:-} in
    darwin*) prefix="/opt/homebrew" ;;
    linux*) prefix="/home/linuxbrew/.linuxbrew" ;;
    *) return 1 ;;
  esac
  marker="$prefix/etc/homebrew-shared"
  [[ -e $marker || -L $marker ]] || return 1
  printf '%s\n' "$prefix"
}

_homebrew_resolve_executable() {
  local candidate=$1 directory target hops=0
  [[ $candidate == */* ]] || candidate=./$candidate
  [[ $candidate == /* ]] || candidate=$PWD/$candidate
  while [[ -L $candidate ]]; do
    ((hops += 1))
    ((hops <= 40)) || return 1
    target=$(/usr/bin/readlink "$candidate") || return
    if [[ $target == /* ]]; then
      candidate=$target
    else
      candidate="${candidate%/*}/$target"
    fi
  done
  directory=$(_homebrew_physical_directory "${candidate%/*}/") || return
  printf '%s%s\n' "$directory" "${candidate##*/}"
}

_homebrew_personal_mode() {
  local function_name=$1
  if [[ ${HOMEBREW_SHARED_MODE:-} == full || ${HOMEBREW_SHARED_MODE:-} == selected ]]; then
    printf '%s: Shared Homebrew is active. Run `homebrew-shared-path-remove` first.\n' \
      "$function_name" >&2
    return 1
  fi
}

_homebrew_personal_directory() {
  local managed=$1 directory=$2 function_name=$3 formula=${4:-} managed_directory resolved remedy
  [[ -d $directory ]] || return 0
  managed_directory=$(_homebrew_physical_directory "$managed" 2>/dev/null) ||
    managed_directory="$managed/"
  resolved=$(_homebrew_physical_directory "$directory" 2>/dev/null) || return
  if [[ $resolved == "$managed_directory"* ]]; then
    remedy='Set HOMEBREW_BREW_FILE to a personal Brew executable.'
    if [[ -n $formula ]]; then
      printf -v remedy 'Repair the personal formula, then run `homebrew-tool-path-prepend %q`.' \
        "$formula"
    fi
    printf '%s: %s resolves to %s in shared Homebrew. %s\n' \
      "$function_name" "$directory" "${resolved%/}" "$remedy" >&2
    return 1
  fi
}

# Populate the calling helper's brew_bin and brew_prefix after both checks.
_homebrew_personal_validate() {
  local managed=$1 function_name=$2 resolved physical_prefix physical_managed status
  _homebrew_personal_mode "$function_name" || return
  brew_bin="${HOMEBREW_BREW_FILE:-${HOMEBREW_PREFIX:+${HOMEBREW_PREFIX%/}/bin/brew}}"
  if [[ -z $brew_bin ]]; then
    printf '%s: No personal Homebrew is configured. %s\n' "$function_name" \
      'Set HOMEBREW_BREW_FILE to a personal Brew executable.' >&2
    return 127
  fi
  physical_managed=$(_homebrew_physical_directory "$managed" 2>/dev/null) ||
    physical_managed="$managed/"

  if [[ ! -f $brew_bin || ! -x $brew_bin ]]; then
    printf '%s: %s is unavailable. Set HOMEBREW_BREW_FILE to an executable personal Brew.\n' \
      "$function_name" "$brew_bin" >&2
    return 127
  fi
  resolved=$(_homebrew_resolve_executable "$brew_bin") || return
  if [[ $brew_bin == "$managed/"* || $resolved == "$physical_managed"* ||
    $brew_bin -ef $managed/bin/brew || $brew_bin -ef $managed/Homebrew/bin/brew ]]; then
    printf '%s: %s resolves to %s in shared Homebrew. %s\n' \
      "$function_name" "$brew_bin" "$resolved" \
      'Set HOMEBREW_BREW_FILE to a personal Brew executable.' >&2
    return 1
  fi
  [[ $brew_bin == /* ]] || brew_bin="$PWD/$brew_bin"
  if brew_prefix=$("$brew_bin" --prefix); then
    brew_prefix=${brew_prefix%/}
  else
    status=$?
    printf '%s: %s --prefix failed. Check HOMEBREW_BREW_FILE and retry.\n' \
      "$function_name" "$brew_bin" >&2
    return "$status"
  fi
  if [[ $brew_prefix != /* || ! -d $brew_prefix/bin ]] ||
    ! physical_prefix=$(_homebrew_physical_directory "$brew_prefix"); then
    printf '%s: %s reported an unavailable prefix (%s). Check HOMEBREW_BREW_FILE and retry.\n' \
      "$function_name" "$brew_bin" "$brew_prefix" >&2
    return 1
  fi
  if [[ $physical_prefix == "$physical_managed"* ]]; then
    printf '%s: %s reports the shared Homebrew prefix %s (resolved to %s). %s\n' \
      "$function_name" "$brew_bin" "$brew_prefix" "${physical_prefix%/}" \
      'Set HOMEBREW_BREW_FILE to a personal Brew executable.' >&2
    return 1
  fi
  _homebrew_personal_directory "$managed" "$brew_prefix/bin" "$function_name" || return
  _homebrew_personal_directory "$managed" "$brew_prefix/sbin" "$function_name"
}

_homebrew_personal_record() {
  local brew_prefix=$1 brew_bin=$2 tracked='' selected='' entry remaining=$PATH:
  shift 2
  # Capture the activated paths in lookup order, excluding unrelated PATH entries.
  if [[ ${HOMEBREW_PERSONAL_ACTIVE:-} == "$brew_prefix" ]]; then
    tracked=${HOMEBREW_PERSONAL_PATHS:-}
  fi
  for entry in "$@"; do
    tracked="$tracked:$entry"
  done
  while [[ -n $remaining ]]; do
    entry=${remaining%%:*}
    remaining=${remaining#*:}
    [[ -n $entry && :$tracked: == *:"$entry":* && :$selected: != *:"$entry":* ]] || continue
    selected="${selected:+$selected:}$entry"
  done
  export HOMEBREW_PREFIX="$brew_prefix" HOMEBREW_BREW_FILE="$brew_bin"
  export HOMEBREW_PERSONAL_ACTIVE="$brew_prefix" HOMEBREW_PERSONAL_PATHS="$selected"
}

_homebrew_personal_shellenv() {
  local brew_bin=$1 brew_prefix=$2 function_name=$3 init status
  # Force shellenv to emit its settings even if the personal paths are already first.
  if init=$(PATH=${PATH#"$brew_prefix/bin:"} "$brew_bin" shellenv bash) && (
    unset HOMEBREW_PREFIX
    eval "$init" >/dev/null &&
      [[ ${HOMEBREW_PREFIX:-} == "$brew_prefix" || ${HOMEBREW_PREFIX:-} -ef $brew_prefix ]]
  ); then
    eval "$init"
  else
    status=$?
    printf '%s: %s shellenv failed. Check HOMEBREW_BREW_FILE and retry.\n' \
      "$function_name" "$brew_bin" >&2
    return "$status"
  fi
}

_homebrew_personal_activate() {
  local managed=$1 function_name=$2 brew_bin brew_prefix
  _homebrew_personal_validate "$managed" "$function_name" || return
  _homebrew_personal_shellenv "$brew_bin" "$brew_prefix" "$function_name" || return
  path-prepend "$brew_prefix/bin" "$brew_prefix/sbin"
  _homebrew_personal_record "$brew_prefix" "$brew_bin" "$brew_prefix/bin" "$brew_prefix/sbin"
  hash -r
}

_homebrew_personal_restore() {
  local managed=$1 function_name=$2 brew_bin brew_prefix entry formula full=false
  local kept_path=":$PATH:" saved=${HOMEBREW_PERSONAL_PATHS:-} keep
  local -a paths=()
  _homebrew_personal_validate "$managed" "$function_name" || return
  if [[ -n ${HOMEBREW_PERSONAL_ACTIVE:-} && $HOMEBREW_PERSONAL_ACTIVE != "$brew_prefix" ]]; then
    printf '%s: Personal Homebrew changed from %s to %s. %s\n' \
      "$function_name" "$HOMEBREW_PERSONAL_ACTIVE" "$brew_prefix" \
      'Run `homebrew-path-prepend` to activate it.' >&2
    return 1
  fi
  if [[ ! ${HOMEBREW_PERSONAL_PATHS+x} && -n ${HOMEBREW_CELLAR:-} &&
    -n ${HOMEBREW_REPOSITORY:-} ]]; then
    saved="$brew_prefix/bin:$brew_prefix/sbin"
  fi
  saved+=:
  while [[ -n $saved ]]; do
    entry=${saved%%:*}
    saved=${saved#*:}
    keep=true
    case $entry in
      "$brew_prefix/bin") full=true ;;
      "$brew_prefix/sbin") ;;
      "$brew_prefix/opt/"*"/bin")
        formula=${entry#"$brew_prefix/opt/"}
        formula=${formula%/bin}
        [[ -n $formula && $formula != */* && $formula != . && $formula != .. ]] || continue
        _homebrew_personal_directory "$managed" "$entry" "$function_name" "$formula" || keep=false
        ;;
      *) continue ;;
    esac
    if [[ $keep == true && -d $entry ]]; then
      paths+=("$entry")
    else
      while [[ $kept_path == *":$entry:"* ]]; do
        kept_path=${kept_path/":$entry:"/:}
      done
    fi
  done
  kept_path=${kept_path#:}
  export PATH="${kept_path%:}"
  if [[ -z ${paths[0]:-} ]]; then
    unset HOMEBREW_PREFIX HOMEBREW_CELLAR HOMEBREW_REPOSITORY
    unset HOMEBREW_PERSONAL_ACTIVE HOMEBREW_PERSONAL_PATHS
    export HOMEBREW_BREW_FILE="$brew_bin"
    return 0
  fi
  if [[ $full == true ]]; then
    _homebrew_personal_shellenv "$brew_bin" "$brew_prefix" "$function_name" || return
  fi
  path-prepend "${paths[@]}"
  unset HOMEBREW_PERSONAL_PATHS
  _homebrew_personal_record "$brew_prefix" "$brew_bin" "${paths[@]}"
  hash -r
}

_homebrew_shared_incomplete() {
  printf '%s: Shared Homebrew is incomplete. %s\n' "${FUNCNAME[1]}" \
    'Ask the administrator to run `sudo ./setup/homebrew-shared/manage.sh apply`.' >&2
  return 1
}

# Keep the managed prefix opt-in, including during an incomplete first install.
_homebrew_shared_startup() {
  local prefix helper
  local inherited_mode=${HOMEBREW_SHARED_MODE:-}
  local personal_prefix=${HOMEBREW_PERSONAL_ACTIVE:-} candidate=''
  local -a personal_paths
  prefix=$(_homebrew_managed_prefix) || return 0
  helper="$prefix/etc/homebrew-shared/env.sh"

  # A configured candidate does not opt a fresh managed shell into personal Brew.
  if [[ -z $inherited_mode && -z $personal_prefix ]]; then
    if [[ -n ${HOMEBREW_PREFIX:-} && -n ${HOMEBREW_CELLAR:-} &&
      -n ${HOMEBREW_REPOSITORY:-} && ${HOMEBREW_PREFIX:-} != "$prefix" &&
      ! ${HOMEBREW_PREFIX:-} -ef $prefix ]]; then
      # Inherit an existing shellenv from before the personal activation flag.
      personal_prefix=$HOMEBREW_PREFIX
    else
      candidate=${HOMEBREW_BREW_FILE:-${HOMEBREW_PREFIX:+${HOMEBREW_PREFIX%/}/bin/brew}}
    fi
  fi

  # shellcheck source=/dev/null
  if [[ -r $helper ]] && source "$helper" &&
    declare -F _homebrew_shared_clear _homebrew_shared_restore >/dev/null; then
    if [[ $inherited_mode == full || $inherited_mode == selected ]]; then
      _homebrew_shared_restore "$prefix"
      return
    fi
    _homebrew_shared_clear "$prefix"
  else
    homebrew-shared-path-prepend() { _homebrew_shared_incomplete; }
    homebrew-shared-path-remove() { return 0; }
    homebrew-shared-tool-list() { _homebrew_shared_incomplete; }
    homebrew-shared-tool-path-prepend() { _homebrew_shared_incomplete; }
    homebrew-shared-tool-path-remove() { _homebrew_shared_incomplete; }
    homebrew-shared-toolchain() { _homebrew_shared_incomplete; }
    homebrew-shared-run() { _homebrew_shared_incomplete; }
    owner_brew() { _homebrew_shared_incomplete; }
    if [[ ${HOMEBREW_SHARED_SAVED_MANPATH+x} ]]; then
      export MANPATH="$HOMEBREW_SHARED_SAVED_MANPATH"
    fi
    _homebrew_remove_paths "$prefix"
    if [[ -n ${HOMEBREW_SHARED_TOOLCHAIN:-} ]]; then
      unset CC CXX
      if [[ ${HOMEBREW_SHARED_SAVED_CC+x} ]]; then
        export CC="$HOMEBREW_SHARED_SAVED_CC"
      fi
      if [[ ${HOMEBREW_SHARED_SAVED_CXX+x} ]]; then
        export CXX="$HOMEBREW_SHARED_SAVED_CXX"
      fi
    fi
  fi

  if [[ ${HOMEBREW_PREFIX:-} == "$prefix" || ${HOMEBREW_PREFIX:-} -ef $prefix ]]; then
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
  unset HOMEBREW_SHARED_MODE HOMEBREW_SHARED_FORMULAE HOMEBREW_SHARED_TOOLCHAIN
  unset HOMEBREW_SHARED_SAVED_CC HOMEBREW_SHARED_SAVED_CXX HOMEBREW_SHARED_SAVED_MANPATH
  unset _homebrew_shared_paths

  if [[ -z $inherited_mode && -n $personal_prefix ]]; then
    if [[ ${1:-} != initialize ]]; then
      if [[ -n ${HOMEBREW_PERSONAL_PATHS:-} ]]; then
        IFS=: read -r -a personal_paths <<<"$HOMEBREW_PERSONAL_PATHS"
        path-prepend "${personal_paths[@]}"
      fi
      return 0
    fi
    if _homebrew_personal_restore "$prefix" "WARNING, ${BASH_SOURCE[0]##*/}"; then
      return 0
    fi
    _homebrew_remove_paths "$personal_prefix"
  fi
  if [[ -n $candidate && $candidate != "$prefix/"* && ! $candidate -ef $prefix/bin/brew &&
    ! $candidate -ef $prefix/Homebrew/bin/brew ]]; then
    export HOMEBREW_BREW_FILE="$candidate"
  fi
  unset HOMEBREW_PREFIX HOMEBREW_CELLAR HOMEBREW_REPOSITORY
  unset HOMEBREW_PERSONAL_ACTIVE HOMEBREW_PERSONAL_PATHS
}

if _homebrew_managed_prefix >/dev/null; then
  _homebrew_shared_startup initialize
  return 0
fi

# Configure HOMEBREW_BREW_FILE in local_env.bash for a custom installation.
_brew_bin="${HOMEBREW_BREW_FILE:-}"

# Use Homebrew already available through PATH.
if [[ -z "$_brew_bin" ]] && has-cmd brew; then
  _brew_bin=$(command -v brew)
fi

# Otherwise check the standard installation locations.
if [[ -z "$_brew_bin" ]]; then
  case ${OSTYPE:-} in
    darwin*) _brew_bin="/opt/homebrew/bin/brew" ;;

    linux*)
      for _candidate in \
        "/home/linuxbrew/.linuxbrew/bin/brew" \
        "$HOME/.linuxbrew/bin/brew"; do
        if [[ -x "$_candidate" ]]; then
          _brew_bin="$_candidate"
          break
        fi
      done
      ;;
  esac
fi

if [[ -n "$_brew_bin" && -x "$_brew_bin" ]]; then
  # `brew shellenv` does not take a shell-name argument.
  shell-init "$_brew_bin" shellenv || {
    printf 'WARNING, %s: skipped Homebrew because %s shellenv failed. Check HOMEBREW_BREW_FILE.\n' \
      "${BASH_SOURCE[0]##*/}" "$_brew_bin" >&2
  }
fi

unset _candidate _brew_bin
