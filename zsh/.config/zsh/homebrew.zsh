# ~/.config/zsh/homebrew.zsh
# Homebrew / Linuxbrew initialization.

# Prepend Homebrew's global bin directories to PATH.
homebrew-path-prepend() {
  emulate -L zsh

  local brew_prefix=${HOMEBREW_PREFIX:-} managed_prefix

  if (($#)); then
    print -u2 -- "Usage: $funcstack[1]"
    return 2
  fi
  if managed_prefix=$(_homebrew_managed_prefix); then
    _homebrew_personal_activate "$managed_prefix" "$funcstack[1]"
    return
  fi

  if [[ -z $brew_prefix && ${HOMEBREW_BREW_FILE:-} == */bin/brew ]]; then
    brew_prefix=${HOMEBREW_BREW_FILE%/bin/brew}
  fi

  if [[ -z $brew_prefix ]]; then
    print -u2 -- "$funcstack[1]: Homebrew prefix is unknown." \
      'Set HOMEBREW_BREW_FILE to your Brew executable.'
    return 127
  fi

  if [[ ! -d $brew_prefix/bin ]]; then
    print -u2 -- "$funcstack[1]: $brew_prefix/bin is missing." \
      'Set HOMEBREW_BREW_FILE and HOMEBREW_PREFIX for your installation.'
    return 1
  fi

  path-prepend "$brew_prefix/bin" "$brew_prefix/sbin"
  rehash
}

# Remove Homebrew-managed directories from PATH.
homebrew-path-remove() {
  emulate -L zsh

  local brew_prefix=${HOMEBREW_PREFIX:-}
  local entry
  local -a brew_prefixes=(
    "/opt/homebrew"
    "/home/linuxbrew/.linuxbrew"
    "$HOME/.linuxbrew"
  )
  local -a kept_path=()

  if (($#)); then
    print -u2 -- "Usage: $funcstack[1]"
    return 2
  fi
  _homebrew_personal_mode "$funcstack[1]" || return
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

  typeset -gU path PATH

  for entry in "${path[@]}"; do
    for brew_prefix in "${brew_prefixes[@]}"; do
      if [[ $entry == "$brew_prefix" || $entry == "$brew_prefix"/* ]]; then
        continue 2
      fi
    done

    kept_path+=("$entry")
  done

  path=("${kept_path[@]}")
  export PATH
  rehash
}

# Prepend installed Homebrew formula bin directories to PATH.
homebrew-tool-path-prepend() {
  emulate -L zsh

  local formula
  local brew_prefix=${HOMEBREW_PREFIX:-} brew_bin managed_prefix
  local formula_bin
  local -a formula_bins=()

  if (($# == 0)); then
    print -u2 -- "Usage: $funcstack[1] FORMULA..."
    return 2
  fi

  for formula in "$@"; do
    if [[ -z $formula || $formula == */* || $formula == *:* || $formula == . || $formula == .. ]]; then
      print -u2 -- "Usage: $funcstack[1] FORMULA..."
      return 2
    fi
  done

  if managed_prefix=$(_homebrew_managed_prefix); then
    _homebrew_personal_validate "$managed_prefix" "$funcstack[1]" || return
  elif [[ -z $brew_prefix && ${HOMEBREW_BREW_FILE:-} == */bin/brew ]]; then
    brew_prefix=${HOMEBREW_BREW_FILE%/bin/brew}
  fi

  if [[ -z $brew_prefix ]]; then
    print -u2 -- "$funcstack[1]: Homebrew prefix is unknown." \
      'Run `homebrew-path-prepend` first.'
    return 127
  fi

  for formula in "$@"; do
    formula_bin="$brew_prefix/opt/$formula/bin"

    if [[ ! -d $formula_bin ]]; then
      print -u2 -- \
        "$funcstack[1]: $formula_bin is missing." \
        'Check `brew list` for the installed formula name and bin path.'
      return 1
    fi
    if [[ -n $managed_prefix ]]; then
      _homebrew_personal_directory "$managed_prefix" "$formula_bin" "$funcstack[1]" "$formula" ||
        return
    fi

    formula_bins+=("$formula_bin")
  done

  path-prepend "${formula_bins[@]}"
  if [[ -n $managed_prefix ]]; then
    _homebrew_personal_record "$brew_prefix" "$brew_bin" "${formula_bins[@]}"
  fi
  rehash
}

# Used in command substitutions to keep the caller's working directory.
_homebrew_physical_directory() {
  emulate -L zsh

  local directory=$1
  [[ $directory == /* ]] || directory=./$directory
  builtin cd -q -P -- "$directory" || return
  directory=$PWD
  if [[ $directory == //* && $directory -ef ${directory#/} ]]; then
    directory=${directory#/}
  fi
  print -r -- "${directory%/}/"
}

_homebrew_filter_path() {
  emulate -L zsh

  local prefix=$2 physical_prefix directory entry
  local -a kept
  physical_prefix=$(_homebrew_physical_directory "$prefix" 2>/dev/null) || physical_prefix=''
  for entry in "${(@s/:/)1}"; do
    [[ $entry != "$prefix" && $entry != "$prefix/"* ]] || continue
    if [[ -n $entry && -d $entry ]] &&
      directory=$(_homebrew_physical_directory "$entry" 2>/dev/null); then
      [[ -z $physical_prefix || $directory != "$physical_prefix"* ]] || continue
    fi
    kept+=("$entry")
  done
  print -r -- "${(j/:/)kept}"
}

_homebrew_remove_paths() {
  emulate -L zsh

  PATH=$(_homebrew_filter_path "${PATH:-}" "$1")
  if [[ -n ${FPATH:-} ]]; then
    FPATH=$(_homebrew_filter_path "$FPATH" "$1")
  fi
  if [[ -n ${INFOPATH:-} ]]; then
    INFOPATH=$(_homebrew_filter_path "$INFOPATH" "$1")
    [[ -n $INFOPATH ]] || unset INFOPATH
  fi
  if [[ -n ${MANPATH:-} ]]; then
    MANPATH=$(_homebrew_filter_path "$MANPATH" "$1")
  fi
  rehash
}

_homebrew_personal_mode() {
  emulate -L zsh

  local function_name=$1
  if [[ ${HOMEBREW_SHARED_MODE:-} == full || ${HOMEBREW_SHARED_MODE:-} == selected ]]; then
    print -u2 -- "$function_name: Shared Homebrew is active." \
      'Run `homebrew-shared-path-remove` first.'
    return 1
  fi
}

_homebrew_personal_directory() {
  emulate -L zsh

  local managed=$1 directory=$2 function_name=$3 formula=${4:-} managed_directory resolved remedy
  [[ -d $directory ]] || return 0
  managed_directory=$(_homebrew_physical_directory "$managed" 2>/dev/null) ||
    managed_directory="$managed/"
  resolved=$(_homebrew_physical_directory "$directory" 2>/dev/null) || return
  if [[ $resolved == "$managed_directory"* ]]; then
    remedy='Set HOMEBREW_BREW_FILE to a personal Brew executable.'
    if [[ -n $formula ]]; then
      remedy="Repair the personal formula, then run \`homebrew-tool-path-prepend ${(q)formula}\`."
    fi
    print -u2 -- "$function_name: $directory resolves to ${resolved%/} in shared Homebrew." \
      "$remedy"
    return 1
  fi
}

# Populate the calling helper's brew_bin and brew_prefix after both checks.
_homebrew_personal_validate() {
  emulate -L zsh

  local managed=$1 function_name=$2 resolved directory physical_prefix physical_managed result
  _homebrew_personal_mode "$function_name" || return
  brew_bin="${HOMEBREW_BREW_FILE:-${HOMEBREW_PREFIX:+${HOMEBREW_PREFIX%/}/bin/brew}}"
  if [[ -z $brew_bin ]]; then
    print -u2 -- "$function_name: No personal Homebrew is configured." \
      'Set HOMEBREW_BREW_FILE to a personal Brew executable.'
    return 127
  fi
  physical_managed=$(_homebrew_physical_directory "$managed" 2>/dev/null) ||
    physical_managed="$managed/"

  if [[ ! -f $brew_bin || ! -x $brew_bin ]]; then
    print -u2 -- "$function_name: $brew_bin is unavailable." \
      'Set HOMEBREW_BREW_FILE to an executable personal Brew.'
    return 127
  fi
  # Resolve the parent first because :A removes .. before following symlinks.
  directory=$(_homebrew_physical_directory "${brew_bin:h}") || return
  resolved="$directory${brew_bin:t}"
  resolved=${resolved:A}
  if [[ $brew_bin == "$managed/"* || $resolved == "$physical_managed"* ||
    $brew_bin -ef $managed/bin/brew || $brew_bin -ef $managed/Homebrew/bin/brew ]]; then
    print -u2 -- "$function_name: $brew_bin resolves to $resolved in shared Homebrew." \
      'Set HOMEBREW_BREW_FILE to a personal Brew executable.'
    return 1
  fi
  [[ $brew_bin == /* ]] || brew_bin="$PWD/$brew_bin"
  if brew_prefix=$("$brew_bin" --prefix); then
    brew_prefix=${brew_prefix%/}
  else
    result=$?
    print -u2 -- "$function_name: $brew_bin --prefix failed. Check HOMEBREW_BREW_FILE and retry."
    return "$result"
  fi
  if [[ $brew_prefix != /* || ! -d $brew_prefix/bin ]] ||
    ! physical_prefix=$(_homebrew_physical_directory "$brew_prefix"); then
    print -u2 -- "$function_name: $brew_bin reported an unavailable prefix ($brew_prefix)." \
      'Check HOMEBREW_BREW_FILE and retry.'
    return 1
  fi
  if [[ $physical_prefix == "$physical_managed"* ]]; then
    print -u2 -- "$function_name: $brew_bin reports the shared Homebrew prefix $brew_prefix" \
      "(resolved to ${physical_prefix%/})." \
      'Set HOMEBREW_BREW_FILE to a personal Brew executable.'
    return 1
  fi
  _homebrew_personal_directory "$managed" "$brew_prefix/bin" "$function_name" || return
  _homebrew_personal_directory "$managed" "$brew_prefix/sbin" "$function_name"
}

_homebrew_personal_record() {
  emulate -L zsh

  local brew_prefix=$1 brew_bin=$2 entry
  shift 2
  local -a tracked=("$@") selected
  # Capture the activated paths in lookup order, excluding unrelated PATH entries.
  if [[ ${HOMEBREW_PERSONAL_ACTIVE:-} == "$brew_prefix" && -n ${HOMEBREW_PERSONAL_PATHS:-} ]]; then
    tracked+=("${(@s/:/)HOMEBREW_PERSONAL_PATHS}")
  fi
  for entry in "${path[@]}"; do
    ((${tracked[(Ie)$entry]} && ! ${selected[(Ie)$entry]})) || continue
    selected+=("$entry")
  done
  export HOMEBREW_PREFIX="$brew_prefix" HOMEBREW_BREW_FILE="$brew_bin"
  export HOMEBREW_PERSONAL_ACTIVE="$brew_prefix" HOMEBREW_PERSONAL_PATHS="${(j/:/)selected}"
}

_homebrew_personal_shellenv() {
  emulate -L zsh

  local brew_bin=$1 brew_prefix=$2 function_name=$3 init result
  # Force shellenv to emit its settings even if the personal paths are already first.
  if init=$(PATH=${PATH#"$brew_prefix/bin:"} "$brew_bin" shellenv zsh) && (
    unset HOMEBREW_PREFIX
    eval "$init" >/dev/null &&
      [[ ${HOMEBREW_PREFIX:-} == "$brew_prefix" || ${HOMEBREW_PREFIX:-} -ef $brew_prefix ]]
  ); then
    eval "$init"
  else
    result=$?
    print -u2 -- "$function_name: $brew_bin shellenv failed. Check HOMEBREW_BREW_FILE and retry."
    return "$result"
  fi
}

_homebrew_personal_activate() {
  emulate -L zsh

  local managed=$1 function_name=$2 brew_bin brew_prefix
  _homebrew_personal_validate "$managed" "$function_name" || return
  _homebrew_personal_shellenv "$brew_bin" "$brew_prefix" "$function_name" || return
  path-prepend "$brew_prefix/bin" "$brew_prefix/sbin"
  _homebrew_personal_record "$brew_prefix" "$brew_bin" "$brew_prefix/bin" "$brew_prefix/sbin"
  rehash
}

_homebrew_personal_restore() {
  emulate -L zsh

  local managed=$1 function_name=$2 startup=$3 brew_bin brew_prefix entry formula full=false
  local saved=${HOMEBREW_PERSONAL_PATHS:-} keep
  local -a paths kept_path=("${path[@]}")
  _homebrew_personal_validate "$managed" "$function_name" || return
  if [[ -n ${HOMEBREW_PERSONAL_ACTIVE:-} && $HOMEBREW_PERSONAL_ACTIVE != "$brew_prefix" ]]; then
    print -u2 -- "$function_name: Personal Homebrew changed" \
      "from $HOMEBREW_PERSONAL_ACTIVE to $brew_prefix." \
      'Run `homebrew-path-prepend` to activate it.'
    return 1
  fi
  if [[ ! ${HOMEBREW_PERSONAL_PATHS+x} && -n ${HOMEBREW_CELLAR:-} &&
    -n ${HOMEBREW_REPOSITORY:-} ]]; then
    saved="$brew_prefix/bin:$brew_prefix/sbin"
  fi
  for entry in "${(@s/:/)saved}"; do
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
      kept_path=("${(@)kept_path:#${(b)entry}}")
    fi
  done
  path=("${kept_path[@]}")
  if (($#paths == 0)); then
    unset HOMEBREW_PREFIX HOMEBREW_CELLAR HOMEBREW_REPOSITORY
    unset HOMEBREW_PERSONAL_ACTIVE HOMEBREW_PERSONAL_PATHS
    export HOMEBREW_BREW_FILE="$brew_bin"
    return 0
  fi
  if [[ $startup == initialize && $full == true ]]; then
    _homebrew_personal_shellenv "$brew_bin" "$brew_prefix" "$function_name" || return
  fi
  path-prepend "${paths[@]}"
  unset HOMEBREW_PERSONAL_PATHS
  _homebrew_personal_record "$brew_prefix" "$brew_bin" "${paths[@]}"
  rehash
}

_homebrew_shared_incomplete() {
  print -u2 -- "$funcstack[2]: Shared Homebrew is incomplete." \
    'Ask the administrator to run `sudo ./setup/homebrew-shared/manage.sh apply`.'
  return 1
}

# Keep the managed prefix opt-in, including during an incomplete first install.
_homebrew_shared_startup() {
  emulate -L zsh

  local prefix helper
  local inherited_mode=${HOMEBREW_SHARED_MODE:-}
  local personal_prefix=${HOMEBREW_PERSONAL_ACTIVE:-} candidate=''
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

  if [[ -r $helper ]] && source "$helper" &&
    ((${+functions[_homebrew_shared_clear]} && ${+functions[_homebrew_shared_restore]})); then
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
    if (($# == 0)); then
      if [[ -n ${HOMEBREW_PERSONAL_PATHS:-} ]]; then
        path-prepend "${(@s/:/)HOMEBREW_PERSONAL_PATHS}"
      fi
      return 0
    fi
    if _homebrew_personal_restore "$prefix" "WARNING, ${${(%):-%x}:t}" "$1"; then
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
  if [[ -o login || -o interactive ]]; then
    _homebrew_shared_startup initialize
  else
    _homebrew_shared_startup inherit
  fi
  return 0
fi

# A non-login interactive shell normally inherits Homebrew's environment.
[[ -n ${HOMEBREW_PREFIX:-} ]] && return 0

_brew_bin="${HOMEBREW_BREW_FILE:-}"

if [[ -z $_brew_bin ]] && command -v brew >/dev/null 2>&1; then
  _brew_bin=$(command -v brew)
fi

if [[ -z $_brew_bin ]]; then
  case ${OSTYPE:-} in
    darwin*) _brew_bin="/opt/homebrew/bin/brew" ;;

    linux*)
      for _candidate in \
        "/home/linuxbrew/.linuxbrew/bin/brew" \
        "$HOME/.linuxbrew/bin/brew"; do
        if [[ -x $_candidate ]]; then
          _brew_bin=$_candidate
          break
        fi
      done
      ;;
  esac
fi

if [[ -n $_brew_bin && -x $_brew_bin ]]; then
  if ! _brew_init_code=$("$_brew_bin" shellenv) || ! eval "$_brew_init_code"; then
    print -u2 -- "WARNING, ${${(%):-%x}:t}: skipped Homebrew because $_brew_bin shellenv failed." \
      'Check HOMEBREW_BREW_FILE.'
  fi
fi

unset _brew_init_code _candidate _brew_bin
