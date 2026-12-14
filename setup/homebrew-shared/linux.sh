#!/bin/bash

# Sourced by manage.sh, which provides the shared account and CLI state.
# shellcheck disable=SC2034,SC2154

platform_init() {
  owner=linuxbrew
  owner_home=/home/linuxbrew
  prefix=/home/linuxbrew/.linuxbrew
  owner_home_mode=0711
  bootstrap_bin=/opt/bootstrap/bin
  require_command getfacl
}

platform_prerequisites() {
  case "$architecture" in
    x86_64 | aarch64) ;;
    *) fail "Linux architecture $architecture is unsupported. Run on x86_64 or aarch64." ;;
  esac

  local tool
  for tool in getent sudo flock /usr/bin/perl; do
    require_command "$tool"
  done
  [[ -x /usr/bin/gcc && -x /usr/bin/g++ ]] ||
    fail 'System GCC or G++ is missing. Install both compilers through the system package manager.'
}

platform_owner_tools() {
  local requirement="$1" entry brewed_git="$prefix/opt/git/bin/git"
  local brewed_curl="$prefix/opt/curl/bin/curl"
  owner_path=/usr/bin:/bin:/usr/sbin:/sbin
  if [[ "$requirement" == brewed || -f "$admin_dir/.bootstrap-tools-ready" ]]; then
    for entry in "$brewed_git" "$brewed_curl"; do
      [[ -f "$entry" && -x "$entry" ]] ||
        fail "Brewed executable $entry is missing. Restore the formula in $prefix and rerun apply."
      validate_executable "$entry"
    done
    owner_git="$brewed_git"
    owner_curl="$brewed_curl"
    return
  fi

  if exists "${bootstrap_bin%/*}"; then
    check_directory "${bootstrap_bin%/*}" 0
    if exists "$bootstrap_bin"; then
      check_directory "$bootstrap_bin" 0
      check_tree "${bootstrap_bin%/*}" 0
      for entry in "$bootstrap_bin"/*; do
        if [[ -L "$entry" && -x "$entry" && ! -d "$entry" ]]; then
          validate_executable "$entry" "${bootstrap_bin%/*}"
        fi
      done
      owner_path="$bootstrap_bin:$owner_path"
    fi
  fi
  owner_git="$(PATH="$owner_path" type -P git)" ||
    fail "Bootstrap Git is missing. Install compatible Git or provide it in $bootstrap_bin."
  owner_curl="$(PATH="$owner_path" type -P curl)" ||
    fail "Bootstrap curl is missing. Install compatible curl or provide it in $bootstrap_bin."
}

platform_account() {
  local account_record group_record
  account_record="$(getent passwd "$owner")" ||
    fail "Cannot inspect account $owner. Restore its system account record and retry."
  [[ "$(cut -d : -f 6 <<<"$account_record")" == "$owner_home" ]] ||
    fail "Account $owner has the wrong home. Set its home to $owner_home and retry."

  group_record="$(getent group "$owner_gid")" ||
    fail "Cannot inspect primary GID $owner_gid. Restore the dedicated group for $owner and retry."
  [[ "${group_record##*:}" == "" || "${group_record##*:}" == "$owner" ]] ||
    fail "The primary group of $owner has other members. Remove them from the group and retry."
  local conflicting_users
  conflicting_users="$(getent passwd | awk -F : -v owner="$owner" -v gid="$owner_gid" '
    $4 == gid && $1 != owner { print $1 }
  ')" || fail "Cannot inspect group members for $owner. Restore the system account database."
  [[ -z "$conflicting_users" ]] ||
    fail "Accounts $conflicting_users share the primary GID of $owner. Assign them a different GID."
}

platform_create_account() {
  require_command useradd
  useradd --user-group --no-create-home --home-dir "$owner_home" --shell /sbin/nologin "$owner"
}

platform_preflight() {
  printf 'int main(void) { return 0; }\n' | as_owner /usr/bin/gcc -x c - -o /dev/null ||
    fail "System GCC cannot link as $owner. Repair the system C development tools and retry apply."
  printf 'int main() { return 0; }\n' | as_owner /usr/bin/g++ -x c++ - -o /dev/null ||
    fail "System G++ cannot link as $owner. Repair the system C++ development tools and retry apply."
  as_owner /usr/bin/gcc --version | sed -n '1p'
  as_owner /usr/bin/g++ --version | sed -n '1p'

  platform_verify_owner_tools
  platform_verify_owner_https
}

platform_verify_owner_https() {
  as_owner /usr/bin/env GIT_TERMINAL_PROMPT=0 "$owner_git" ls-remote \
    https://github.com/Homebrew/brew.git HEAD >/dev/null ||
    fail "Git at $owner_git failed to reach github.com over HTTPS as $owner. Fix HTTPS access and retry apply."
  as_owner "$owner_curl" -q -fsSL --proto '=https' --proto-redir '=https' \
    --connect-timeout 15 --max-time 60 --output /dev/null "$installer_url" ||
    fail "curl at $owner_curl failed to reach the installer over HTTPS as $owner. Fix HTTPS access and retry apply."
}

platform_verify_owner_tools() (
  local git_version git_number curl_version status=0 run_as="as $owner"
  local git_min=2.30.0 curl_min=7.41.0 brewed_git="$prefix/opt/git/bin/git"
  local install_location="in $bootstrap_bin"
  local -a version_command=(as_owner)
  if [[ "$owner_git" == "$brewed_git" ]]; then
    install_location="with Homebrew under $prefix"
  fi
  # A root caller must run brewed tools as the dedicated owner.
  if [[ "$action" == plan ]] &&
    { ((EUID != 0)) || [[ ! -f "$admin_dir/.bootstrap-tools-ready" ]]; }; then
    cd /usr || fail 'Cannot enter /usr for version checks. Restore directory access and retry.'
    version_command=(/usr/bin/env -i PATH="$owner_path" LC_ALL=C)
    run_as='during plan'
  fi
  git_version="$("${version_command[@]}" "$owner_git" --version)" ||
    fail "Git at $owner_git cannot run $run_as. Repair that executable and retry apply."
  curl_version="$("${version_command[@]}" "$owner_curl" --version)" ||
    fail "curl at $owner_curl cannot run $run_as. Repair that executable and retry apply."
  printf '%s\n' "$git_version"
  printf '%s\n' "$curl_version" | sed -n '1p'
  git_number="${git_version#git version }"
  if [[ "$(printf '%s\n' "$git_min" "$git_number" | sort -V | head -n 1)" != "$git_min" ]]; then
    printf 'homebrew-shared: %s %s\n' "Git at $owner_git reports $git_version." \
      "Install Git $git_min or newer $install_location, then retry apply." >&2
    status=1
  fi
  curl_version="${curl_version%%$'\n'*}"
  curl_version="${curl_version#curl }"
  if [[ ($status == 0 || "$action" == plan) &&
    "$(printf '%s\n' "$curl_min" "${curl_version%% *}" | sort -V | head -n 1)" != "$curl_min" ]]; then
    printf 'homebrew-shared: %s %s\n' "curl at $owner_curl reports $curl_version." \
      "Install curl $curl_min or newer $install_location, then retry apply." >&2
    status=1
  fi
  if ((status != 0)) && [[ "$owner_git" != "$brewed_git" ]]; then
    local mamba_platform bootstrap_root="${bootstrap_bin%/*}"
    case "$architecture" in
      x86_64) mamba_platform=linux-64 ;;
      aarch64) mamba_platform=linux-aarch64 ;;
      *) return "$status" ;;
    esac
    cat >&2 <<EOF

Install Micromamba, Git, and curl under $bootstrap_root.

  (
    set -e
    micromamba_tmp=\$(mktemp -d)
    trap 'rm -rf -- "\$micromamba_tmp"' EXIT
    curl -q -fsSL --proto '=https' --proto-redir '=https' \\
      "https://micro.mamba.pm/api/micromamba/$mamba_platform/latest" \\
      -o "\$micromamba_tmp/micromamba.tar.bz2"
    tar -xjf "\$micromamba_tmp/micromamba.tar.bz2" -C "\$micromamba_tmp" bin/micromamba
    sudo install -D -m 0755 "\$micromamba_tmp/bin/micromamba" "$bootstrap_root/micromamba"
    sudo install -d -m 0755 "$bootstrap_bin"
    sudo -H "$bootstrap_root/micromamba" create --always-copy -p "$bootstrap_root/tools" \\
      --override-channels -c conda-forge 'git>=$git_min' 'curl>=$curl_min'
    sudo chmod -R go-w "$bootstrap_root/tools"
    sudo ln -sT ../tools/bin/git "$bootstrap_bin/git"
    sudo ln -sT ../tools/bin/curl "$bootstrap_bin/curl"
  )

Keep the environment and links in the root-owned bootstrap tree. If a link
destination already exists, review it before replacing it. Rerun plan to check
the versions, then apply to test HTTPS as $owner.
EOF
  fi
  return "$status"
)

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
    ')" || fail "Cannot check ACLs under $path. Repair access to that path and retry."
  [[ -z "$grants" ]] || fail "Conflicting ACL entries at $grants. Correct those entries and retry."
}

platform_lock() {
  local status=0
  flock -n 9 || status=$?
  case $status in
    0) return 0 ;;
    1) return 1 ;;
    *) fail "Cannot lock $owner_home (exit $status). Check filesystem support for directory locks." ;;
  esac
}
