# ~/.config/bash/homebrew.bash
# Homebrew / Linuxbrew initialization.

# Prepend Homebrew's global bin directories to PATH.
homebrew-path-prepend() {
  local brew_prefix="${HOMEBREW_PREFIX:-}"

  if [[ -z "$brew_prefix" && ${HOMEBREW_BREW_FILE:-} == */bin/brew ]]; then
    brew_prefix=${HOMEBREW_BREW_FILE%/bin/brew}
  fi

  if [[ -z "$brew_prefix" ]]; then
    printf '%s: Homebrew prefix not found.\n' "${FUNCNAME[0]}" >&2
    return 127
  fi

  if [[ ! -d "$brew_prefix/bin" ]]; then
    printf '%s: bin directory not found: %s\n' \
      "${FUNCNAME[0]}" "$brew_prefix/bin" >&2
    return 1
  fi

  path-prepend "$brew_prefix/bin" "$brew_prefix/sbin"
  hash -r
}

# Remove Homebrew-managed directories from PATH.
homebrew-path-remove() {
  local brew_prefix
  local entry
  local joined_path
  local -a brew_prefixes=(
    /opt/homebrew
    /home/linuxbrew/.linuxbrew
    "$HOME/.linuxbrew"
  )
  local -a kept_entries=()
  local -a path_entries=()

  if [[ -n ${HOMEBREW_PREFIX:-} ]]; then
    brew_prefixes+=("$HOMEBREW_PREFIX")
  elif [[ ${HOMEBREW_BREW_FILE:-} == */bin/brew ]]; then
    brew_prefixes+=("${HOMEBREW_BREW_FILE%/bin/brew}")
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
  local brew_prefix="${HOMEBREW_PREFIX:-}"
  local formula_bin
  local -a formula_bins=()

  if (($# == 0)); then
    printf 'Usage: %s FORMULA...\n' "${FUNCNAME[0]}" >&2
    return 2
  fi

  for formula in "$@"; do
    if [[ -z "$formula" || "$formula" == */* || "$formula" == . || "$formula" == .. ]]; then
      printf 'Usage: %s FORMULA...\n' "${FUNCNAME[0]}" >&2
      return 2
    fi
  done

  if [[ -z "$brew_prefix" && ${HOMEBREW_BREW_FILE:-} == */bin/brew ]]; then
    brew_prefix=${HOMEBREW_BREW_FILE%/bin/brew}
  fi

  if [[ -z "$brew_prefix" ]]; then
    printf '%s: Homebrew prefix not found.\n' "${FUNCNAME[0]}" >&2
    return 127
  fi

  for formula in "$@"; do
    formula_bin="$brew_prefix/opt/$formula/bin"

    if [[ ! -d "$formula_bin" ]]; then
      printf '%s: formula bin directory not found: %s\n' \
        "${FUNCNAME[0]}" "$formula_bin" >&2
      return 1
    fi

    formula_bins+=("$formula_bin")
  done

  path-prepend "${formula_bins[@]}"
  hash -r
}

# Keep the managed prefix opt-in, including during an incomplete first install.
_homebrew_shared_startup() {
  local prefix personal_brew entry kept='' selected='' separator=''
  local remaining=${PATH-}: ready=false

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
    hash -r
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

  while [[ -n $remaining ]]; do
    entry=${remaining%%:*}
    remaining=${remaining#*:}
    case $entry in
      "$prefix" | "$prefix/"*) continue ;;
      "/etc/homebrew-shared/tools/"*)
        if [[ $ready == true ]]; then
          selected="${selected:+$selected:}$entry"
        fi
        continue
        ;;
    esac
    kept+="$separator$entry"
    separator=:
  done
  export PATH="$kept"
  hash -r

  if [[ ${1:-} == initialize ]]; then
    personal_brew=${HOMEBREW_BREW_FILE:-${HOMEBREW_PREFIX:+$HOMEBREW_PREFIX/bin/brew}}
    if [[ -x $personal_brew ]]; then
      shell-init "$personal_brew" shellenv ||
        printf 'WARNING, %s: brew init failed\n' "${BASH_SOURCE[0]##*/}" >&2
    fi
  fi
  if [[ -n $selected ]]; then
    export PATH="$selected${PATH:+:$PATH}"
    hash -r
  fi
}

if [[ -d "/etc/homebrew-shared" ]]; then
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
    darwin*)
      # Apple Silicon, then Intel macOS.
      for _candidate in \
        /opt/homebrew/bin/brew \
        /usr/local/bin/brew; do
        if [[ -x "$_candidate" ]]; then
          _brew_bin="$_candidate"
          break
        fi
      done
      ;;

    linux*)
      for _candidate in \
        /home/linuxbrew/.linuxbrew/bin/brew \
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
    printf 'WARNING, %s: brew init failed\n' "${BASH_SOURCE[0]##*/}" >&2
  }
fi

unset _candidate _brew_bin
