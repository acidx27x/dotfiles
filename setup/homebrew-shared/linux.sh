#!/bin/bash

# Sourced by manage.sh, which provides the shared account and CLI state.
# shellcheck disable=SC2034,SC2154

platform_init() {
  owner=linuxbrew
  owner_home=/home/linuxbrew
  prefix=/home/linuxbrew/.linuxbrew
  system_etc=/etc
  owner_path=/opt/bootstrap/bin:/usr/bin:/bin:/usr/sbin:/sbin
  owner_git="$(PATH="$owner_path" type -P git)" || owner_git=''
  owner_curl="$(PATH="$owner_path" type -P curl)" || owner_curl=''
}

platform_prerequisites() {
  case "$architecture" in
    x86_64 | aarch64) ;;
    *) fail "Homebrew requires x86_64 or aarch64 on Linux." ;;
  esac

  local tool
  for tool in getent getfacl sudo flock; do
    require_command "$tool"
  done
  [[ -x /usr/bin/gcc && -x /usr/bin/g++ ]] ||
    fail 'Install the system GCC and G++ development tools.'
  for tool in git curl; do
    PATH="$owner_path" command -v "$tool" ||
      fail "Install $tool or provide it in /opt/bootstrap/bin."
  done
  printf '%s\n' 'Apply will test the system compilers, Git over HTTPS, and curl TLS as linuxbrew.'
}

platform_account() {
  local account_record group_record
  account_record="$(getent passwd "$owner")" || fail "Cannot inspect account $owner."
  [[ "$(cut -d : -f 6 <<<"$account_record")" == "$owner_home" ]] ||
    fail "Account $owner must use $owner_home as its home."

  group_record="$(getent group "$owner_gid")" || fail "Cannot inspect primary GID $owner_gid."
  [[ "${group_record##*:}" == "" || "${group_record##*:}" == "$owner" ]] ||
    fail "The primary group of $owner has other members."
  getent passwd | awk -F : -v owner="$owner" -v gid="$owner_gid" '
    $4 == gid && $1 != owner { print "Conflicting primary group member: " $1; conflict = 1 }
    END { exit conflict }
  ' || fail "The primary group of $owner has other members."
}

platform_create_account() {
  require_command useradd
  useradd --user-group --no-create-home --home-dir "$owner_home" --shell /sbin/nologin "$owner"
}

platform_prepare_home() {
  ensure_directory "$owner_home" "$owner_uid" 0711 "$owner_gid"
}

platform_preflight() {
  local git_version curl_version

  printf 'int main(void) { return 0; }\n' | as_owner /usr/bin/gcc -x c - -o /dev/null ||
    fail "The system C compiler cannot build and link a program as $owner."
  printf 'int main() { return 0; }\n' | as_owner /usr/bin/g++ -x c++ - -o /dev/null ||
    fail "The system C++ compiler cannot build and link a program as $owner."
  as_owner /usr/bin/gcc --version | sed -n '1p'
  as_owner /usr/bin/g++ --version | sed -n '1p'

  git_version="$(as_owner git --version)" || fail "Git cannot run as $owner."
  curl_version="$(as_owner curl --version)" || fail "curl cannot run as $owner."
  printf '%s\n' "$git_version"
  printf '%s\n' "$curl_version" | sed -n '1p'
  [[ "$(printf '%s\n' 2.30.0 "${git_version#git version }" | sort -V | head -n 1)" == 2.30.0 ]] ||
    fail 'Git 2.30.0 or newer is required. Check /opt/bootstrap/bin.'
  curl_version="${curl_version%%$'\n'*}"
  curl_version="${curl_version#curl }"
  [[ "$(printf '%s\n' 7.41.0 "${curl_version%% *}" | sort -V | head -n 1)" == 7.41.0 ]] ||
    fail 'curl 7.41.0 or newer is required. Check /opt/bootstrap/bin.'

  as_owner /usr/bin/env GIT_TERMINAL_PROMPT=0 git ls-remote \
    https://github.com/Homebrew/brew.git HEAD >/dev/null ||
    fail "Git cannot reach github.com over HTTPS as $owner."
  as_owner curl -q -fsSL --proto '=https' --proto-redir '=https' \
    --connect-timeout 15 --max-time 60 --output /dev/null "$installer_url" ||
    fail "curl cannot reach the Homebrew installer over HTTPS as $owner."
}

platform_stat() {
  stat -c '%u %g %a' -- "$1"
}

platform_acl() {
  local path="$1" recursive="$2" allowed_uid="$3" allowed_gid="$4" access="${5:-}" grants
  local -a options=(-pens)
  [[ "$recursive" != yes ]] || options+=(-RP)
  grants="$(getfacl "${options[@]}" -- "$path" | awk -F : \
    -v uid="$allowed_uid" -v gid="$allowed_gid" -v access="$access" '
      /^# file: / { path = substr($0, 9); next }
      /^# group: / { group = substr($0, 10); next }
      /^(default:)?(user|group|other):/ {
        line = $0
        sub(/^default:/, "", line)
        split(line, acl, ":")
        # With -e, named entries and the owning group include the mask-adjusted rights.
        effective = (line ~ /#effective:/ ? acl[4] : acl[3])
        if (acl[1] == "user" && (acl[2] == "" || acl[2] == "0" || acl[2] == uid)) next
        if (acl[1] == "group") {
          if (gid != "" && acl[2] == gid) next
          if (acl[2] == "" && $0 !~ /^default:/ && group == gid) next
        }
        if (effective ~ /w/ || ($0 !~ /^default:/ &&
          ((access ~ /r/ && effective !~ /r/) || (access ~ /x/ && effective !~ /x/)))) {
          print path ": " $0
        }
      }
    ')" || fail "Cannot check ACLs under $path."
  [[ -z "$grants" ]] || fail "Conflicting ACL entries: $grants"
}

platform_lock() {
  flock -n 9
}

platform_replace_link() {
  mv -fT -- "$1" "$2"
}
