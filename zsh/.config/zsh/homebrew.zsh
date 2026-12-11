# ~/.config/zsh/homebrew.zsh
# Homebrew / Linuxbrew initialization.

# Prepend Homebrew's global bin directories to PATH.
homebrew-path-prepend() {
  emulate -L zsh

  local brew_prefix=${HOMEBREW_PREFIX:-}

  if [[ -z $brew_prefix && ${HOMEBREW_BREW_FILE:-} == */bin/brew ]]; then
    brew_prefix=${HOMEBREW_BREW_FILE%/bin/brew}
  fi

  if [[ -z $brew_prefix ]]; then
    print -u2 -- "$funcstack[1]: Homebrew prefix not found."
    return 127
  fi

  if [[ ! -d $brew_prefix/bin ]]; then
    print -u2 -- "$funcstack[1]: bin directory not found: $brew_prefix/bin"
    return 1
  fi

  path-prepend "$brew_prefix/bin" "$brew_prefix/sbin"
  rehash
}

# Remove Homebrew-managed directories from PATH.
homebrew-path-remove() {
  emulate -L zsh

  local brew_prefix
  local entry
  local -a brew_prefixes=(
    /opt/homebrew
    /home/linuxbrew/.linuxbrew
    "$HOME/.linuxbrew"
  )
  local -a kept_path=()

  if [[ -n ${HOMEBREW_PREFIX:-} ]]; then
    brew_prefixes+=("$HOMEBREW_PREFIX")
  elif [[ ${HOMEBREW_BREW_FILE:-} == */bin/brew ]]; then
    brew_prefixes+=("${HOMEBREW_BREW_FILE%/bin/brew}")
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
  local brew_prefix=${HOMEBREW_PREFIX:-}
  local formula_bin
  local -a formula_bins=()

  if (($# == 0)); then
    print -u2 -- "Usage: $funcstack[1] FORMULA..."
    return 2
  fi

  for formula in "$@"; do
    if [[ -z $formula || $formula == */* || $formula == . || $formula == .. ]]; then
      print -u2 -- "Usage: $funcstack[1] FORMULA..."
      return 2
    fi
  done

  if [[ -z $brew_prefix && ${HOMEBREW_BREW_FILE:-} == */bin/brew ]]; then
    brew_prefix=${HOMEBREW_BREW_FILE%/bin/brew}
  fi

  if [[ -z $brew_prefix ]]; then
    print -u2 -- "$funcstack[1]: Homebrew prefix not found."
    return 127
  fi

  for formula in "$@"; do
    formula_bin="$brew_prefix/opt/$formula/bin"

    if [[ ! -d $formula_bin ]]; then
      print -u2 -- \
        "$funcstack[1]: formula bin directory not found: $formula_bin"
      return 1
    fi

    formula_bins+=("$formula_bin")
  done

  path-prepend "${formula_bins[@]}"
  rehash
}

# Keep the managed prefix opt-in, including during an incomplete first install.
_homebrew_shared_startup() {
  emulate -L zsh

  local prefix personal_brew entry init ready=false init_status=0
  local -a kept_path selected_path

  [[ -d "/etc/homebrew-shared" ]] || return 0
  case ${OSTYPE:-} in
    darwin*) prefix="/opt/homebrew" ;;
    linux*) prefix="/home/linuxbrew/.linuxbrew" ;;
    *) return 0 ;;
  esac

  [[ ! -r "/etc/homebrew-shared/env.sh" ]] || ready=true
  if [[ $ready == true && ${HOMEBREW_SHARED_MODE:-} == full &&
    ${HOMEBREW_PREFIX:-} == "$prefix" ]]; then
    path-prepend "$prefix/bin" "$prefix/sbin"
    rehash
    return 0
  fi

  if [[ ${HOMEBREW_PREFIX:-} == "$prefix" || ${HOMEBREW_PREFIX:-} -ef $prefix ]]; then
    unset HOMEBREW_PREFIX HOMEBREW_CELLAR HOMEBREW_REPOSITORY
  fi
  if [[ ${HOMEBREW_BREW_FILE:-} == "$prefix/"* ||
    ${HOMEBREW_BREW_FILE:-} -ef $prefix/bin/brew ]]; then
    unset HOMEBREW_BREW_FILE
  fi
  if [[ $ready == false || ${HOMEBREW_SHARED_MODE:-} == full ]]; then
    unset HOMEBREW_SHARED_MODE
  fi

  for entry in "${path[@]}"; do
    case $entry in
      "$prefix" | "$prefix/"*) continue ;;
      "/etc/homebrew-shared/tools/"*)
        if [[ $ready == true ]]; then
          selected_path+=("$entry")
        fi
        continue
        ;;
    esac
    kept_path+=("$entry")
  done
  path=("${kept_path[@]}")
  rehash

  if [[ ${1:-} == initialize ]]; then
    personal_brew=${HOMEBREW_BREW_FILE:-${HOMEBREW_PREFIX:+$HOMEBREW_PREFIX/bin/brew}}
    if [[ -x $personal_brew ]]; then
      { init=$("$personal_brew" shellenv) && eval "$init"; } || init_status=$?
    fi
  fi
  path=("${selected_path[@]}" "${path[@]}")
  rehash
  return $init_status
}

if [[ -d "/etc/homebrew-shared" ]]; then
  _homebrew_shared_startup initialize || {
    print -u2 -- "WARNING, ${${(%):-%x}:t}: brew init failed."
  }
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
    darwin*)
      for _candidate in \
        /opt/homebrew/bin/brew \
        /usr/local/bin/brew; do
        if [[ -x $_candidate ]]; then
          _brew_bin=$_candidate
          break
        fi
      done
      ;;

    linux*)
      for _candidate in \
        /home/linuxbrew/.linuxbrew/bin/brew \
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
  if _brew_init_code=$("$_brew_bin" shellenv); then
    eval "$_brew_init_code" || {
      print -u2 -- "WARNING, ${${(%):-%x}:t}: brew init failed."
      unset _brew_init_code _candidate _brew_bin
      return 1
    }
  else
    print -u2 -- "WARNING, ${${(%):-%x}:t}: brew init failed."
    unset _brew_init_code _candidate _brew_bin
    return 1
  fi
fi

unset _brew_init_code _candidate _brew_bin
