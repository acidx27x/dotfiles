#!/usr/bin/env bash

set -euo pipefail

readonly HOMEBREW_INSTALL_URL="https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh"
DRY_RUN=false
INSTALLER_FILE=""

usage() {
  cat <<'EOF'
Usage: setup/homebrew.sh [--dry-run] [--help]

Set up Homebrew on Linux or native Apple Silicon macOS and link the repository's configuration.
Install missing entries from the global Brewfile. Setup may use sudo to create a missing standard
install directory for your account. On a shared host, set HOMEBREW_BREW_FILE or HOMEBREW_PREFIX
to an existing personal installation.

Options:
  --dry-run  Show the planned operations without using sudo, changing files, or downloading.
  -h, --help Show this help text.
EOF
}

log_info() {
  printf '[INFO] %s\n' "$*" >&2
}

log_dry_run() {
  printf '[DRY-RUN] %s\n' "$*" >&2
}

fail_with_status() {
  local status=$1
  shift
  printf '[ERROR] %s\n' "$*" >&2
  exit "$status"
}

fail() {
  fail_with_status 1 "$@"
}

cleanup() {
  if [[ -n "$INSTALLER_FILE" && -f "$INSTALLER_FILE" ]]; then
    rm -f -- "$INSTALLER_FILE"
  fi
}

trap cleanup EXIT

require_command() {
  local command_name="$1"

  command -v "$command_name" >/dev/null 2>&1 ||
    fail "Required command not found: $command_name. Install it and rerun setup/homebrew.sh."
}

parse_args() {
  while (($# > 0)); do
    case "$1" in
      --dry-run)
        DRY_RUN=true
        ;;
      -h | --help)
        usage
        exit 0
        ;;
      *)
        fail "Unknown argument: $1. Run setup/homebrew.sh --help for usage."
        ;;
    esac
    shift
  done
}

find_brew() {
  local platform=$1 standard=$2 candidate
  local -a candidates=("$standard/bin/brew")
  if candidate=$(type -P brew); then
    printf '%s\n' "$candidate"
    return
  fi
  [[ $platform != Linux ]] || candidates+=("$HOME/.linuxbrew/bin/brew")
  for candidate in "${candidates[@]}"; do
    if [[ -f $candidate && -x $candidate ]]; then
      printf '%s\n' "$candidate"
      return
    fi
  done
  return 1
}

personal_prefix() {
  local candidate=$1 managed=$2 resolved reported physical
  local remedy='Set HOMEBREW_BREW_FILE to your personal brew executable and retry.'
  [[ -f $candidate && -x $candidate ]] || fail "No executable at $candidate. $remedy"
  if [[ -n $managed ]]; then
    resolved=$(resolve_destination "$candidate") || fail "Cannot resolve $candidate. $remedy"
    if [[ $candidate == "$managed/"* ]]; then
      fail "$candidate belongs to the managed installation at $managed. $remedy"
    fi
    if [[ -d $managed ]]; then
      managed=$(resolve_destination "$managed") ||
        fail "Cannot inspect $managed. Ask the administrator to check its permissions."
    fi
    if [[ $resolved == "$managed/"* || $candidate -ef "$managed/bin/brew" ||
      $candidate -ef "$managed/Homebrew/bin/brew" ]]; then
      fail "$candidate resolves to $resolved in the managed installation at $managed. $remedy"
    fi
  fi

  reported=$("$candidate" --prefix) || fail_with_status "$?" "$candidate --prefix failed. $remedy"
  [[ $reported == /* && -d $reported ]] ||
    fail "$candidate reported an invalid prefix '$reported'. $remedy"
  physical=$(resolve_destination "$reported") ||
    fail "Cannot access the prefix $reported reported by $candidate. $remedy"
  if [[ -n $managed && ($physical == "$managed" || $physical == "$managed/"*) ]]; then
    fail "$candidate reports $reported, which resolves to $physical in the managed installation." \
      "$remedy"
  fi
  case $physical in
    / | /usr | /usr/local | /etc | /etc/* | /private/etc | /private/etc/* | \
      /bin | /bin/* | /sbin | /sbin/* | /usr/bin | /usr/bin/* | /usr/sbin | /usr/sbin/* | \
      /usr/local/bin | /usr/local/bin/* | /usr/local/sbin | /usr/local/sbin/*)
      fail "$candidate reports $reported. Setup would write into system directories at $physical." \
        'Use a separate personal Homebrew prefix and retry.'
      ;;
  esac
  validate_prefix_write_paths "$physical"
  printf '%s\n' "$reported"
}

main() {
  local brew_bin=""
  local brew_config
  local brew_prefix
  local brew_source
  local brewfile
  local command_name
  local dotfiles_root
  local managed_marker
  local managed_prefix=""
  local needs_stow=true
  local platform architecture standard_prefix
  local script_dir
  local status stow_bin
  local xdg_config_home

  parse_args "$@"
  require_command uname

  platform="$(uname -s)" || fail_with_status "$?" 'uname -s failed. Repair uname and retry.'
  case "$platform" in
    Darwin)
      architecture=$(uname -m) || fail_with_status "$?" 'uname -m failed. Repair uname and retry.'
      [[ $architecture == arm64 ]] ||
        fail "macOS Homebrew setup requires Apple Silicon (current architecture: $architecture)." \
          'Use a native arm64 shell on an Apple Silicon Mac.'
      standard_prefix=/opt/homebrew
      ;;
    Linux) standard_prefix=/home/linuxbrew/.linuxbrew ;;
    *) fail "Unsupported platform: $platform. Run this setup on Linux or native Apple Silicon macOS." ;;
  esac

  [[ ${HOME:-} == /* ]] || fail 'HOME must be absolute. Set HOME to your home directory and retry.'
  ((EUID != 0)) || fail 'Run setup/homebrew.sh from your regular user account.'

  managed_marker="$standard_prefix/etc/homebrew-shared"
  if [[ -e $managed_marker || -L $managed_marker ]]; then
    managed_prefix=$standard_prefix
    # shellcheck disable=SC2016 # Literal command in the diagnostic.
    case ${HOMEBREW_SHARED_MODE:-} in
      full | selected) fail 'Shared Homebrew is active. Run `homebrew-shared-path-remove` first.' ;;
    esac
  fi

  script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)" ||
    fail 'Cannot locate setup/homebrew.sh. Run it from a readable dotfiles checkout.'
  # shellcheck source=./homebrew-shared/paths.sh
  source "$script_dir/homebrew-shared/paths.sh" ||
    fail "Cannot load $script_dir/homebrew-shared/paths.sh. Restore the checkout and retry."
  dotfiles_root=${script_dir%/*}
  xdg_config_home="$HOME/.config"
  brew_config="$xdg_config_home/homebrew"
  brew_source="$dotfiles_root/brew/.config/homebrew"
  brewfile="$brew_source/Brewfile"

  [[ -f "$brewfile" && -r "$brewfile" ]] ||
    fail "Cannot read $brewfile. Restore the repository Brewfile and retry."

  if [[ -d "$brew_config" && ! -L "$brew_config" &&
    "$brew_config/Brewfile" -ef "$brewfile" &&
    "$brew_config/brew.env" -ef "$brew_source/brew.env" ]]; then
    needs_stow=false
  fi

  brew_bin=${HOMEBREW_BREW_FILE:-${HOMEBREW_PREFIX:+${HOMEBREW_PREFIX%/}/bin/brew}}
  if [[ -z $brew_bin ]]; then
    [[ -z $managed_prefix ]] ||
      fail "$managed_prefix is reserved for shared Homebrew." \
        'Set HOMEBREW_BREW_FILE or HOMEBREW_PREFIX to your personal installation and retry.'
    brew_bin=$(find_brew "$platform" "$standard_prefix") || brew_bin=''
  elif [[ -z $managed_prefix && -z ${HOMEBREW_BREW_FILE:-} &&
    $brew_bin == "$standard_prefix/bin/brew" && ! -e $brew_bin && ! -L $brew_bin ]]; then
    brew_bin=''
  fi
  if [[ -z $brew_bin ]]; then
    validate_prefix_write_paths "$standard_prefix"
    local parent=$standard_prefix
    while [[ ! -e $parent ]]; do
      parent=${parent%/*}
      parent=${parent:-/}
    done
    if [[ ! -d $parent || ! -w $parent || ! -x $parent ]]; then
      if [[ ! -d $parent || $parent == "$standard_prefix" ]]; then
        local preparation="Ask the administrator to make $standard_prefix writable by your account."
        if [[ $DRY_RUN == true ]]; then
          log_dry_run "$parent cannot be used for installation. $preparation"
        else
          fail "Cannot install at $standard_prefix with sudo disabled. $preparation"
        fi
      elif [[ $DRY_RUN == true ]]; then
        log_dry_run "Would use sudo to create $standard_prefix for the current user."
      else
        local group_id
        require_command sudo
        group_id=$(/usr/bin/id -g) || fail 'Cannot determine the current group ID.'
        log_info "Creating the Homebrew directory for the current user: $standard_prefix"
        # Recheck after sudo authentication in case another installation created the prefix.
        sudo -- /bin/sh -c '
          [ ! -e "$1" ] && [ ! -L "$1" ] || exit 1
          exec /usr/bin/install -d -m 0755 -o "$2" -g "$3" "$1"
        ' sh "$standard_prefix" "$EUID" "$group_id" ||
          fail_with_status "$?" "Could not create $standard_prefix with sudo." \
            'Check sudo access and directory ownership, then retry.'
      fi
    fi
  fi
  if [[ -z $brew_bin && $DRY_RUN == false ]]; then
    for command_name in curl mktemp rm; do
      require_command "$command_name"
    done
    [[ -x /bin/bash ]] || fail 'The installer requires /bin/bash. Install Bash there and retry.'

    INSTALLER_FILE="$(mktemp "${TMPDIR:-/tmp}/homebrew-install.XXXXXX")" ||
      fail_with_status "$?" "Cannot stage the installer in ${TMPDIR:-/tmp}." \
        'Set TMPDIR to a writable directory and retry.'
    log_info "Downloading the official Homebrew installer."
    curl --fail --silent --show-error --location \
      --output "$INSTALLER_FILE" "$HOMEBREW_INSTALL_URL" ||
      fail_with_status "$?" "Download failed. Check access to $HOMEBREW_INSTALL_URL and retry."
    log_info 'Running the official Homebrew installer with sudo disabled.'
    HOMEBREW_NO_SUDO=1 HOMEBREW_PREFIX="$standard_prefix" /bin/bash "$INSTALLER_FILE" ||
      fail_with_status "$?" "Installer failed at $standard_prefix with sudo disabled." \
        'Resolve the installer error above and rerun setup/homebrew.sh.'
    brew_bin="$standard_prefix/bin/brew"
    [[ -f $brew_bin && -x $brew_bin ]] ||
      fail "Installer finished but $brew_bin is missing." \
        'Set HOMEBREW_BREW_FILE to the installed executable and retry.'
  fi
  if [[ -n $brew_bin ]]; then
    [[ $brew_bin == /* ]] || brew_bin="$PWD/$brew_bin"
    brew_prefix=$(personal_prefix "$brew_bin" "$managed_prefix") || exit "$?"
    log_info "Using Homebrew: $brew_bin"
  fi

  if [[ "$DRY_RUN" == "true" ]]; then
    if [[ -z "$brew_bin" ]]; then
      log_dry_run "Would download and run $HOMEBREW_INSTALL_URL with sudo disabled."
    fi
    if [[ "$needs_stow" == "true" ]]; then
      log_dry_run "Would ensure GNU Stow is installed with Homebrew."
      log_dry_run "Would preflight and restow package 'brew' into: $HOME"
    fi
    log_dry_run "Would install missing entries from the global Brewfile: $brewfile"
    return
  fi

  if [[ "$needs_stow" == "true" ]]; then
    stow_bin="$brew_prefix/bin/stow"
    if [[ ! -x "$stow_bin" ]]; then
      log_info 'Installing GNU Stow.'
      "$brew_bin" install stow ||
        fail_with_status "$?" 'Stow installation failed. Resolve the Brew error above and retry.'
    fi
    [[ -f $stow_bin && -x $stow_bin ]] ||
      fail "No executable at $stow_bin. Run $(printf '%q' "$brew_bin") reinstall stow and retry."

    log_info "Restowing the Homebrew package into $HOME."
    PATH="${stow_bin%/*}:$PATH" "$script_dir/stow.sh" restow --package brew || {
      status=$?
      log_info 'Resolve the Stow error above, then rerun setup/homebrew.sh.'
      exit "$status"
    }
  fi

  log_info 'Installing missing entries from the global Brewfile.'
  XDG_CONFIG_HOME="$xdg_config_home" "$brew_bin" bundle --global --no-upgrade ||
    fail_with_status "$?" 'Homebrew Bundle failed.' \
      'Resolve the Brewfile error above and rerun setup/homebrew.sh.'

  log_info 'Homebrew setup complete.'
  if [[ "$needs_stow" == "true" ]]; then
    log_info 'Next: finish dotfile setup, then close this terminal and open a new one.'
  fi
}

main "$@"
