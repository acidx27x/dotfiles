# shellcheck shell=bash disable=SC2034,SC2154
# Appended only to the fixture's copy of its native OS backend. The test owns the whole tree.
platform_init() {
  owner=testbrew
  owner_home="$FIXTURE/owner"
  prefix="$FIXTURE/prefix"
  system_etc="$FIXTURE/etc"
  bootstrap_bin="$FIXTURE/opt/bootstrap/bin"
  owner_path=/usr/bin:/bin:/usr/sbin:/sbin
  owner_curl="$bootstrap_bin/curl"
}

platform_prerequisites() { :; }
platform_account() { :; }
platform_create_account() { touch "$FIXTURE/account"; }
if [[ $platform == Darwin ]]; then
  platform_preflight() { :; }
fi
validate_admin_parent() { check_directory "$system_etc" 0; }

getfacl() { "$FIXTURE_GETFACL" "$@"; }

mktemp() {
  if [[ ${2:-} == "$admin_dir/.apply."* && -e $FIXTURE/interrupt-stage ]]; then
    kill -TERM "$$"
    return 1
  fi
  command mktemp "$@"
}

mv() {
  local attempt
  if [[ ${3:-} == "$admin_dir/env.sh" && -e $FIXTURE/pause-publish &&
    ! -e $FIXTURE/publish-ready ]]; then
    touch "$FIXTURE/publish-ready"
    for ((attempt = 0; attempt < 100; attempt++)); do
      sleep 0.1
    done
    return 1
  fi
  command mv "$@"
}

# Enforce the older macOS file-and-command contract when exercising it on Linux.
if [[ $platform == Linux && ${FIXTURE_MACOS_LOCK:-} == 1 ]]; then
  lockf() {
    [[ $# -eq 4 && $1 == -s && $2 == -t && $3 == 0 && $4 == 9 ]] || return 2
    [[ ! -e $FIXTURE/lock-tool-error ]] || return 73
    [[ ! -e $FIXTURE/no-lockf ]] || return 127
    printf 'usage: lockf [-kns] [-t seconds] file command [arguments]\n' >&2
    return 64
  }
fi

# Model the two identities while using real stat modes, directories, symlinks, locks and ACLs.
id() {
  if [[ ${2:-} == testbrew ]]; then
    [[ -e "$FIXTURE/account" ]] || return 1
    case $1 in
      -u | -g) echo 8100 ;;
      -Gn) echo testbrew ;;
      *) return 1 ;;
    esac
  else
    command id "$@"
  fi
}

platform_stat() {
  local uid fields
  if [[ $platform == Darwin ]]; then
    fields=$(stat -f '%u %g %Lp' "$1") || return
  else
    fields=$(stat -c '%u %g %a' "$1") || return
  fi
  case $1 in
    "$owner_home" | "$owner_home"/* | "$prefix" | "$prefix"/*) uid=8100 ;;
    "$FIXTURE"/*) uid=0 ;;
    *)
      printf '%s\n' "$fields"
      return
      ;;
  esac
  printf '%s %s\n' "$uid" "${fields#* }"
}

find() {
  local -a arguments=()
  while [[ $# -gt 0 ]]; do
    if [[ $1 == -user ]]; then
      arguments+=(-user "$(command id -u)")
      shift 2
    else
      arguments+=("$1")
      shift
    fi
  done
  command find "${arguments[@]}"
}

install() {
  local -a arguments=()
  while [[ $# -gt 0 ]]; do
    case $1 in
      -o | -g) shift 2 ;;
      *)
        arguments+=("$1")
        shift
        ;;
    esac
  done
  command install "${arguments[@]}"
}

sudo() {
  if [[ $1 == -n && $2 == -l ]]; then
    [[ $# == 4 && $3 == -U && $4 == testbrew ]] || return 2
    printf '%s\n' "${FIXTURE_SUDO_LISTING-User testbrew is not allowed to run sudo on buildhost.}"
    return "${FIXTURE_SUDO_STATUS:-0}"
  fi
  [[ $1 == -n && $2 == -u && $3 == testbrew && $4 == -- ]] || return 2
  shift 4
  # The fixture account has no effective write permission when the owner bit is clear.
  if [[ ${!#} == "$prefix" && $(find "$prefix" -perm -0200 -print -quit) != "$prefix" ]]; then
    return 1
  fi
  "$@"
}
