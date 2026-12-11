# shellcheck shell=bash disable=SC2034,SC2154
# Appended only to the fixture's copy of its native OS backend. The test owns the whole tree.
platform_init() {
  owner=testbrew
  owner_home="$FIXTURE/owner"
  prefix="$FIXTURE/prefix"
  system_etc="$FIXTURE/etc"
  owner_path="$FIXTURE/bootstrap:/usr/bin:/bin:/usr/sbin:/sbin"
}

platform_prerequisites() { :; }
platform_account() { :; }
platform_create_account() { touch "$FIXTURE/account"; }
platform_preflight() { :; }
validate_admin_parent() { check_directory "$system_etc" 0; }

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
  [[ $1 != -n || $2 != -l ]] || return 1
  [[ $1 == -n && $2 == -u && $3 == testbrew && $4 == -- ]] || return 2
  shift 4
  "$@"
}
