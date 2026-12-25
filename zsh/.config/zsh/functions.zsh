# ~/.config/zsh/functions.zsh
# User-facing interactive Zsh functions.

# Open SessionX for bare tmux calls outside tmux; forward all other calls unchanged.
tmux() {
  emulate -L zsh

  local sessionx="$HOME/.tmux/plugins/tmux-sessionx/scripts/sessionx.sh"

  if (($# == 0)) && [[ -z ${TMUX:-} && -x $sessionx ]]; then
    local picker="\"\$HOME/.tmux/plugins/tmux-sessionx/scripts/sessionx.sh\""
    if [[ -r "$HOME/.config/tmux/scripts/sessionx.sh" ]]; then
      picker="bash \"\$HOME/.config/tmux/scripts/sessionx.sh\" #{q:session_name}"
    fi
    command tmux new-session \; run-shell -b "$picker"
  else
    command tmux "$@"
  fi
}

# Print the currently running interactive shell.
current-shell() {
  print -r -- "zsh ${ZSH_VERSION:-unknown}"
}

# Print the resolved XDG paths.
print-xdg-paths() {
  printf '%-24s %s\n' \
    XDG_DATA_HOME "$XDG_DATA_HOME" \
    XDG_CONFIG_HOME "$XDG_CONFIG_HOME" \
    XDG_STATE_HOME "$XDG_STATE_HOME" \
    XDG_CACHE_HOME "$XDG_CACHE_HOME" \
    XDG_RUNTIME_DIR "${XDG_RUNTIME_DIR:-<not set>}" \
    XDG_DATA_DIRS "$XDG_DATA_DIRS" \
    XDG_CONFIG_DIRS "$XDG_CONFIG_DIRS" \
    XDG_USER_BIN_HOME "$XDG_USER_BIN_HOME" \
    XDG_DESKTOP_DIR "$XDG_DESKTOP_DIR" \
    XDG_DOWNLOAD_DIR "$XDG_DOWNLOAD_DIR" \
    XDG_TEMPLATES_DIR "$XDG_TEMPLATES_DIR" \
    XDG_PUBLICSHARE_DIR "$XDG_PUBLICSHARE_DIR" \
    XDG_DOCUMENTS_DIR "$XDG_DOCUMENTS_DIR" \
    XDG_MUSIC_DIR "$XDG_MUSIC_DIR" \
    XDG_PICTURES_DIR "$XDG_PICTURES_DIR" \
    XDG_VIDEOS_DIR "$XDG_VIDEOS_DIR"
}

# List user-facing functions available in the current shell.
functions-help() {
  _print-function-catalog 'Zsh user functions:' \
    color-status 'Show the active terminal color configuration.' \
    current-shell 'Print the current interactive shell and version.' \
    detect-encoding 'Detect the likely encoding of a text file.' \
    ffd 'Select a file or directory with fzf, then choose an action.' \
    fgb 'Select Git branches with fzf.' \
    fgf 'Select Git files with fzf.' \
    fgh 'Select Git commit hashes with fzf.' \
    fghelp 'List the short fzf-git functions.' \
    fgs 'Select Git stashes with fzf.' \
    fgt 'Select Git tags with fzf.' \
    fgw 'Select Git worktrees with fzf.' \
    fman 'Find and open a man page with fzf.' \
    frg 'Search file contents with ripgrep, then choose an action.' \
    functions-help 'List available user-facing Zsh functions.' \
    homebrew-path-prepend 'Activate personal Homebrew.' \
    homebrew-path-remove 'Remove personal Homebrew from PATH.' \
    homebrew-shared-path-prepend 'Activate full shared Homebrew.' \
    homebrew-shared-path-remove 'Clear shared Homebrew and its selections.' \
    homebrew-shared-run 'Run a command with the shared GCC or LLVM toolchain.' \
    homebrew-shared-tool-list 'List shared formulae and show their activation state.' \
    homebrew-shared-tool-path-prepend 'Select shared Homebrew formulae.' \
    homebrew-shared-tool-path-remove 'Remove one shared formula selection.' \
    homebrew-shared-toolchain 'Activate the shared GCC or LLVM toolchain.' \
    homebrew-tool-path-prepend 'Prepend personal Homebrew formula bin directories to PATH.' \
    karing-proxy-enable 'Enable the native Karing HTTP, HTTPS, and SOCKS proxy.' \
    l 'List entries with eza in long form.' \
    ldr 'List directories with eza in long form.' \
    ll 'List all entries with eza in long form.' \
    llt 'Show all entries as a detailed eza tree.' \
    ls 'List one entry per line with eza.' \
    lt 'Show entries as an eza tree.' \
    owner_brew 'Run Brew as the shared Homebrew owner using sudo.' \
    print-xdg-paths 'Print the resolved XDG paths.' \
    proxy-disable 'Disable the managed HTTP, HTTPS, and SOCKS proxy variables.' \
    proxy-enable 'Replace proxy endpoints using explicit URLs and an optional bypass list.' \
    proxy-status 'Print common proxy variables.' \
    rm-zone-id 'Delete Windows Zone.Identifier metadata files.' \
    tmux 'Open SessionX for bare tmux calls; otherwise run tmux normally.' \
    to-us-ascii 'Transliterate text files to US-ASCII.' \
    to-utf8 'Convert text files to UTF-8 without a BOM.' \
    to-utf8-bom 'Convert text files to UTF-8 with one BOM.' \
    wsl-is-wsl 'Check whether the current system is WSL. (wsl functions are loaded only under wsl)' \
    wsl-karing-proxy-enable 'Enable the Windows Karing network-sharing proxy.' \
    wsl-windows-drive-is-mounted 'Check whether a Windows drive is mounted.' \
    wsl-windows-drive-is-unmounted 'Check whether a Windows drive is unmounted.' \
    wsl-windows-drive-mount 'Mount one or more Windows drives.' \
    wsl-windows-drive-unmount 'Unmount one or more Windows drives.' \
    utils-help 'List available Zsh configuration utilities.'
}

# Remove Windows download-zone metadata files recursively.
#
# Usage:
#   rm-zone-id
#   rm-zone-id ~/Downloads
rm-zone-id() {
  emulate -L zsh

  local root=${1:-.}

  [[ -d $root ]] || {
    print -u2 -- "Not a directory: $root"
    return 1
  }

  find "$root" \
    -type f \
    -name '*:Zone.Identifier' \
    -print \
    -delete
}

# Detect the likely encoding of a text file.
detect-encoding() {
  emulate -L zsh

  local file=${1:-}
  local encoding=''

  [[ -n $file ]] || {
    print -u2 -- "Usage: $funcstack[1] FILE"
    return 2
  }

  [[ -f $file && -r $file ]] || {
    print -u2 -- "Not a readable regular file: $file"
    return 1
  }

  if has-cmd uchardet; then
    encoding=$(uchardet "$file" 2>/dev/null || true)
  fi

  case $encoding in
    '' | unknown | UNKNOWN)
      has-cmd file || {
        print -u2 -- 'Neither uchardet nor file is available.'
        return 127
      }

      encoding=$(file -b --mime-encoding -- "$file") || return
      ;;
  esac

  case $encoding in
    binary | BINARY)
      print -r -- binary
      ;;

    us-ascii | US-ASCII | ascii | ASCII | utf-8 | UTF-8)
      print -r -- UTF-8
      ;;

    unknown-8bit | UNKNOWN-8BIT | unknown | UNKNOWN | '')
      print -u2 -- "Could not determine encoding: $file"
      return 2
      ;;

    *)
      print -r -- "$encoding"
      ;;
  esac
}

_file_exists_and_rw() {
  emulate -L zsh

  local file=$1

  [[ -f $file && -r $file && -w $file ]] || {
    print -u2 -- "Not a readable and writable regular file: $file"
    return 1
  }
}

_to_utf8_impl() {
  emulate -L zsh

  local add_bom=$1
  shift

  local file encoding temp body signature

  (($# > 0)) || {
    print -u2 -- "Usage: $funcstack[2] FILE..."
    return 2
  }

  has-cmd iconv || {
    print -u2 -- 'iconv is required.'
    return 127
  }

  for file in "$@"; do
    _file_exists_and_rw "$file" || continue

    if ! encoding=$(detect-encoding "$file"); then
      print -u2 -- "Skipping file with unknown encoding: $file"
      continue
    fi

    if [[ $encoding == binary ]]; then
      print -u2 -- "Skipping binary file: $file"
      continue
    fi

    temp=$(mktemp) || return 1
    body=''

    if ! iconv -f "$encoding" -t UTF-8 "$file" >|"$temp"; then
      print -u2 -- "iconv failed for $file using encoding $encoding"
      command rm -f -- "$temp"
      continue
    fi

    signature=$(
      LC_ALL=C od -An -tx1 -N3 "$temp" |
        tr -d ' \n'
    )

    if [[ $signature == efbbbf ]]; then
      body=$(mktemp) || {
        command rm -f -- "$temp"
        return 1
      }

      if ! tail -c +4 -- "$temp" >|"$body"; then
        command rm -f -- "$temp" "$body"
        continue
      fi

      command mv -f -- "$body" "$temp"
      body=''
    fi

    if ((add_bom)); then
      body=$(mktemp) || {
        command rm -f -- "$temp"
        return 1
      }

      if ! {
        printf '\xEF\xBB\xBF'
        command cat -- "$temp"
      } >|"$body"; then
        command rm -f -- "$temp" "$body"
        continue
      fi

      command mv -f -- "$body" "$temp"
      body=''
    fi

    if ! command cat -- "$temp" >|"$file"; then
      print -u2 -- "Failed to overwrite: $file"
      command rm -f -- "$temp"
      continue
    fi

    command rm -f -- "$temp"

    if ((add_bom)); then
      printf 'Converted to UTF-8 with BOM from %s: %s\n' "$encoding" "$file"
    else
      printf 'Converted to UTF-8 from %s: %s\n' "$encoding" "$file"
    fi
  done
}

# Convert files to plain UTF-8, removing an existing BOM.
to-utf8() {
  _to_utf8_impl 0 "$@"
}

# Convert files to UTF-8 and ensure exactly one BOM is present.
to-utf8-bom() {
  _to_utf8_impl 1 "$@"
}

# Transliterate text files to US-ASCII.
to-us-ascii() {
  emulate -L zsh

  local file encoding temp
  local uconv_command=''
  local brew_command=''
  local brew_candidate
  local icu_prefix=''

  (($# > 0)) || {
    print -u2 -- "Usage: $funcstack[1] FILE..."
    return 2
  }

  if has-cmd uconv; then
    uconv_command=$(command -v uconv)
  else
    if [[ -n ${HOMEBREW_BREW_FILE:-} && -x $HOMEBREW_BREW_FILE ]]; then
      brew_command=$HOMEBREW_BREW_FILE
    elif has-cmd brew; then
      brew_command=$(command -v brew)
    else
      for brew_candidate in \
        /opt/homebrew/bin/brew \
        /home/linuxbrew/.linuxbrew/bin/brew \
        "$HOME/.linuxbrew/bin/brew"; do
        if [[ -x $brew_candidate ]]; then
          brew_command=$brew_candidate
          break
        fi
      done
    fi

    if [[ -n $brew_command ]]; then
      icu_prefix=$("$brew_command" --prefix icu4c 2>/dev/null) || icu_prefix=''

      if [[ -n $icu_prefix && -x $icu_prefix/bin/uconv ]]; then
        uconv_command="$icu_prefix/bin/uconv"
      fi
    fi
  fi

  [[ -n $uconv_command ]] || {
    print -u2 -- 'uconv is required (Homebrew: icu4c; Debian/Ubuntu: icu-devtools).'
    return 127
  }

  for file in "$@"; do
    _file_exists_and_rw "$file" || continue

    if ! encoding=$(detect-encoding "$file"); then
      print -u2 -- "Skipping file with unknown encoding: $file"
      continue
    fi

    if [[ $encoding == binary ]]; then
      print -u2 -- "Skipping binary file: $file"
      continue
    fi

    temp=$(mktemp) || return 1

    if ! "$uconv_command" \
      -f "$encoding" \
      -t US-ASCII \
      -x 'Any-Latin; Latin-ASCII' \
      --to-callback stop \
      "$file" >|"$temp"; then
      print -u2 -- "uconv failed for $file using encoding $encoding"
      command rm -f -- "$temp"
      continue
    fi

    if ! command cat -- "$temp" >|"$file"; then
      print -u2 -- "Failed to overwrite: $file"
      command rm -f -- "$temp"
      continue
    fi

    command rm -f -- "$temp"
    printf 'Converted to US-ASCII from %s: %s\n' "$encoding" "$file"
  done
}

# Print common proxy variables, redacting URL credentials.
proxy-status() {
  emulate -L zsh

  local name value scheme remainder
  local -a names=(
    http_proxy
    https_proxy
    HTTP_PROXY
    HTTPS_PROXY
    all_proxy
    ALL_PROXY
    no_proxy
    NO_PROXY
  )

  for name in "${names[@]}"; do
    if (($+parameters[$name])); then
      value=${(P)name}

      case $value in
        *://*@*)
          scheme=${value%%://*}
          remainder=${value#*://}
          remainder=${remainder#*@}
          value="${scheme}://<redacted>@${remainder}"
          ;;
      esac
    else
      value='<unset>'
    fi

    print -r -- "$name=$value"
  done
}

# Replace proxy endpoints, preserving bypass lists unless explicitly supplied.
#
# Usage:
#   proxy-enable --http http://127.0.0.1:7890 --https http://127.0.0.1:7890
#   proxy-enable --socks socks5h://127.0.0.1:7891 --no-proxy 'localhost,127.0.0.1,::1'
# Omitted endpoints are unset. At least one endpoint is required.
proxy-enable() {
  emulate -L zsh

  local http_url='' https_url='' socks_url='' bypass=''
  local bypass_supplied=0
  local previous

  while (($# >= 2)); do
    if [[ $2 == --* || (-z $2 && $1 != --no-proxy) ]]; then
      break
    fi

    case $1 in
      --http) http_url=$2 ;;
      --https) https_url=$2 ;;
      --socks) socks_url=$2 ;;
      --no-proxy)
        bypass=$2
        bypass_supplied=1
        ;;
      *) break ;;
    esac

    shift 2
  done

  if (($#)) || [[ -z $http_url && -z $https_url && -z $socks_url ]]; then
    print -u2 -- "Usage: $funcstack[1]" \
      '[--http URL] [--https URL] [--socks URL] [--no-proxy LIST]'
    return 2
  fi

  previous=$(proxy-status) || return
  unset http_proxy https_proxy HTTP_PROXY HTTPS_PROXY all_proxy ALL_PROXY

  if [[ -n $http_url ]]; then
    typeset -gx http_proxy="$http_url" HTTP_PROXY="$http_url"
  fi
  if [[ -n $https_url ]]; then
    typeset -gx https_proxy="$https_url" HTTPS_PROXY="$https_url"
  fi
  if [[ -n $socks_url ]]; then
    typeset -gx all_proxy="$socks_url" ALL_PROXY="$socks_url"
  fi
  if ((bypass_supplied)); then
    typeset -gx no_proxy="$bypass" NO_PROXY="$bypass"
  fi

  print -r -- 'Proxy enabled.'
  print -r -- 'Previous proxy settings:'
  print -r -- "$previous"
  print -r -- 'Current proxy settings:'
  proxy-status
}

# Enable the local mixed-protocol listener used by native Karing installations.
karing-proxy-enable() {
  emulate -L zsh

  (($# == 0)) || {
    print -u2 -- "Usage: $funcstack[1]"
    return 2
  }

  proxy-enable \
    --http http://127.0.0.1:3067 \
    --https http://127.0.0.1:3067 \
    --socks socks5h://127.0.0.1:3067
}

# Disable the HTTP, HTTPS, and SOCKS proxy variables managed by this configuration.
proxy-disable() {
  emulate -L zsh

  local previous

  previous=$(proxy-status) || return
  unset http_proxy https_proxy HTTP_PROXY HTTPS_PROXY all_proxy ALL_PROXY

  print -r -- 'Proxy disabled.'
  print -r -- 'Previous proxy settings:'
  print -r -- "$previous"
  print -r -- 'Current proxy settings:'
  proxy-status
}

# Load WSL-only helpers without defining them on other systems.
if grep -qiE '(microsoft|wsl)' /proc/sys/kernel/osrelease 2>/dev/null; then
  source "${${(%):-%x}:h}/wsl.zsh"
fi
