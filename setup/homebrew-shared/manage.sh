#!/bin/bash

set -euo pipefail

fail() {
  printf 'homebrew-shared: %s\n' "$*" >&2
  exit 1
}

require_command() {
  command -v "$1" >/dev/null ||
    fail "Required command $1 is missing. Install it through the system package manager and retry."
}

check_mode() {
  local path="$1" uid="$2" allowed_gid="${3:-}" fields mode
  local actual_uid actual_gid
  fields="$(platform_stat "$path")" || fail "Cannot inspect $path. Restore access and retry."
  read -r actual_uid actual_gid mode <<<"$fields"
  [[ "$actual_uid" == "$uid" ]] ||
    fail "Ownership conflict at $path (UID $actual_uid). Verify the path and restore owner UID $uid."
  if (((8#$mode & 0002) != 0)) ||
    { (((8#$mode & 0020) != 0)) && [[ "$actual_gid" != "$allowed_gid" ]]; }; then
    fail "Untrusted write permissions at $path (mode $mode). Remove untrusted write access and retry."
  fi
}

check_directory() {
  local path="$1" uid="$2" gid="${3:-}" access="${4-x}" fields mode
  [[ -d "$path" && ! -L "$path" ]] ||
    fail "$path is missing or is not a real directory. Restore the directory and retry."
  check_mode "$path" "$uid" "$gid"
  platform_acl "$path" no "$uid" "$gid" "$access"
  if [[ -n "$access" ]]; then
    fields="$(platform_stat "$path")"
    mode="${fields##* }"
    (((8#$mode & 0001) == 0001)) ||
      fail "Developers cannot traverse $path. Restore directory search permission and retry."
    if [[ "$access" == rx ]]; then
      (((8#$mode & 0004) == 0004)) ||
        fail "Developers cannot read $path. Restore directory read permission and retry."
    fi
  fi
}

check_file() {
  local path="$1" fields mode
  [[ -f "$path" && ! -L "$path" ]] ||
    fail "$path is missing or is not a regular file. Resolve the path and rerun apply."
  check_mode "$path" 0
  platform_acl "$path" no 0 '' r
  fields="$(platform_stat "$path")"
  mode="${fields##* }"
  (((8#$mode & 0004) == 0004)) ||
    fail "Developers cannot read $path. Restore file read permission and retry."
}

exists() {
  [[ -e "$1" || -L "$1" ]]
}

validate_global_paths() {
  local path destination
  for path in "$global_bin" "$global_bin/brew" "$system_etc/paths.d" "$system_etc/paths.d/homebrew"; do
    destination="$(resolve_destination "$path")" ||
      fail "Cannot resolve $path. Ask the administrator to repair the link and retry."
    case "$destination" in
      "$prefix" | "$prefix/"* | "$owner_home" | "$owner_home/"* | \
        "$admin_dir" | "$admin_dir/"* | "$system_etc/.homebrew-shared.lock")
        fail "$path points to $destination in managed Homebrew." \
          'Ask the administrator to resolve this link before running apply again.'
        ;;
    esac
  done
}

ensure_directory() {
  local path="$1" uid="$2" mode="$3" gid="${4:-}"
  exists "$path" && return 0
  if [[ -n "$gid" ]]; then
    install -d -o "$uid" -g "$gid" -m "$mode" "$path" ||
      fail "Cannot prepare directory $path. Restore write access for the administrator and retry."
  else
    install -d -o "$uid" -m "$mode" "$path" ||
      fail "Cannot prepare directory $path. Restore write access for the administrator and retry."
  fi
}

check_tree() {
  local path="$1" uid="$2" gid="${3:-}" conflict
  local -a group_mode=(-perm -0020)
  [[ -z "$gid" ]] || group_mode+=('!' -group "$gid")
  conflict="$(find "$path" \( ! -user "$uid" -o \
    \( ! -type l \( -perm -0002 -o \( "${group_mode[@]}" \) \) \) -o \
    \( -type f \( -perm -4000 -o -perm -2000 \) \) \) -print -quit)" ||
    fail "Cannot inspect files under $path. Restore access and retry."
  [[ -z "$conflict" ]] ||
    fail "Ownership or permission conflict at $conflict. Review owner and write access and retry."
  platform_acl "$path" yes "$uid" "$gid"
}

validate_admin_parent() {
  check_directory / 0
  if [[ "$platform" == Darwin ]]; then
    [[ -L /etc && /etc -ef "$system_etc" ]] ||
      fail 'Unexpected macOS /etc location. Restore the system link to /private/etc and retry.'
    check_directory /private 0
  fi
  check_directory "$system_etc" 0
}

check_owner_sudo() {
  local listing status=0
  local denial="^User $owner is not allowed to run sudo on [^[:space:]]+[.]$"
  listing="$(sudo -n -l -U "$owner" 2>&1)" || status=$?
  # Some sudo versions return success when the listing contains only a denial.
  if ((status == 0 || status == 1)) && [[ "$listing" =~ $denial ]]; then
    return 0
  fi
  if ((status == 0)) &&
    [[ $'\n'$listing == *$'\n'"User $owner may run the following commands on "* ]]; then
    fail "$owner has sudo privileges. Revoke those privileges and retry."
  fi
  [[ -z "$listing" ]] || printf '%s\n' "$listing" >&2
  fail "Cannot verify sudo privileges for $owner (exit $status)." \
    "Inspect 'sudo -l -U $owner' and retry."
}

validate_state() {
  local entry groups child
  owner_uid=''
  owner_gid=''
  trusted_gid=''
  if owner_uid="$(id -u "$owner" 2>/dev/null)"; then
    owner_gid="$(id -g "$owner")"
    [[ "$owner_uid" != 0 && "$owner_gid" != 0 ]] ||
      fail "$owner has a root UID or GID. Restore its dedicated non-root account and group."
    groups=" $(id -Gn "$owner") "
    case "$groups" in
      *' admin '* | *' wheel '* | *' sudo '* | *' root '*)
        fail "$owner belongs to an administrator group. Remove that membership and retry."
        ;;
    esac
    platform_account
    if [[ "${action:-}" != plan ]] && ((EUID == 0)); then
      check_owner_sudo
    fi
    [[ "$platform" != Linux ]] || trusted_gid="$owner_gid"
  fi

  if exists /opt; then
    check_directory /opt 0
  fi
  if [[ "$platform" == Linux ]]; then
    check_directory /home 0
  else
    check_directory /Users 0
  fi

  if exists "$owner_home"; then
    [[ -n "$owner_uid" ]] ||
      fail "Existing home $owner_home has no dedicated account. Review its ownership before apply."
    if [[ "$platform" == Linux ]]; then
      check_directory "$owner_home" "$owner_uid" "$trusted_gid"
      validate_write_paths "$owner_home" "$owner_home/.cache/Homebrew" "$owner_home/.cache/Homebrew/.cleaned"
    else
      check_directory "$owner_home" "$owner_uid" '' ''
      validate_write_paths "$owner_home" "$owner_home/Library/Caches/Homebrew" \
        "$owner_home/Library/Caches/Homebrew/.cleaned"
    fi
  fi
  if exists "$prefix"; then
    [[ -n "$owner_uid" ]] ||
      fail "Existing prefix $prefix has no dedicated account. Move the installation aside or restore the dedicated owner before apply."
    check_directory "$prefix" "$owner_uid" "$trusted_gid"
    validate_prefix_write_paths "$prefix"
    check_tree "$prefix" "$owner_uid" "$trusted_gid"
  fi

  if exists "$admin_dir"; then
    check_directory "$admin_dir" 0 '' rx
    for entry in Brewfile env.sh .bootstrap-complete .bootstrap-tools-ready; do
      if exists "$admin_dir/$entry"; then
        check_file "$admin_dir/$entry"
      fi
    done
    if exists "$tools_dir"; then
      check_directory "$tools_dir" 0 '' rx
      check_tree "$tools_dir" 0
      for entry in "$tools_dir"/* "$tools_dir"/.[!.]* "$tools_dir"/..?*; do
        exists "$entry" || continue
        check_directory "$entry" 0 '' rx
        for child in "$entry"/* "$entry"/.[!.]* "$entry"/..?*; do
          exists "$child" || continue
          [[ "$child" == "$entry/${entry##*/}" && -L "$child" ]] ||
            fail "Unexpected entry $child in the command directory. Move it aside and rerun apply."
        done
      done
    fi
  fi
}

as_owner() (
  cd /usr
  sudo -n -u "$owner" -- /usr/bin/env -i \
    HOME="$owner_home" USER="$owner" LOGNAME="$owner" PATH="$owner_path" LC_ALL=C \
    NONINTERACTIVE=1 HOMEBREW_NO_SUDO=1 HOMEBREW_NO_AUTO_UPDATE=1 \
    HOMEBREW_NO_INSTALL_CLEANUP=1 HOMEBREW_NO_ANALYTICS=1 "$@"
)

brew_owner() {
  as_owner "$prefix/bin/brew" "$@"
}

verify_brew_prefix() {
  local actual
  validate_executable "$prefix/bin/brew"
  actual="$(brew_owner --prefix)" ||
    fail "Cannot read the prefix from $prefix/bin/brew. Repair that installation and retry."
  [[ "$actual" == "$prefix" ]] ||
    fail "$prefix/bin/brew reports $actual. Restore Brew at $prefix and retry."
}

# Follow each component without allowing a link to refer outside the audited prefix.
validate_executable() {
  local path="$1" boundary="${2:-$prefix}" remaining directory component link fields mode
  local depth=0 uid="$owner_uid" gid="$trusted_gid"
  if [[ "$boundary" != "$prefix" ]]; then
    uid=0
    gid=''
  fi
  [[ "$path" == "$boundary/"* ]] ||
    fail "Executable $path is outside $boundary. Put it under $boundary before retrying."
  remaining="${path#"$boundary/"}"
  directory="$boundary"
  while [[ -n "$remaining" ]]; do
    component="${remaining%%/*}"
    if [[ "$remaining" == */* ]]; then
      remaining="${remaining#*/}"
    else
      remaining=''
    fi
    case "$component" in
      '' | .) continue ;;
      ..)
        [[ "$directory" != "$boundary" ]] ||
          fail "Executable link $path escapes $boundary via '$directory/..'. Repair the link and retry."
        directory="${directory%/*}"
        continue
        ;;
    esac
    if [[ -L "$directory/$component" ]]; then
      ((++depth <= 40)) || fail "Too many symlink hops from $path. Repair the link chain and retry."
      link="$(readlink "$directory/$component")"
      if [[ "$link" == "$boundary/"* ]]; then
        directory="$boundary"
        link="${link#"$boundary/"}"
      elif [[ "$link" == /* ]]; then
        fail "Executable link $path escapes $boundary via $link. Repair the link and retry."
      fi
      remaining="$link${remaining:+/$remaining}"
    else
      directory="$directory/$component"
      fields="$(platform_stat "$directory")" ||
        fail "$path refers to missing $directory. Restore the executable and retry."
      mode="${fields##* }"
      (((8#$mode & 0001) == 0001)) ||
        fail "Developers cannot execute or traverse $directory. Restore execute permission and retry."
      platform_acl "$directory" no "$uid" "$gid" x
    fi
  done
  [[ -f "$directory" && -x "$directory" ]] ||
    fail "$path refers to $directory without an executable file. Restore the executable and retry."
  (((8#$mode & 0004) == 0004)) ||
    fail "Developers cannot read $directory. Restore read permission and retry."
  platform_acl "$directory" no "$uid" "$gid" r
}

record_tool() {
  local target="$1" smoke="${2:-yes}" name="${1##*/}"
  [[ " ${tool_names[*]-} " != *" $name "* ]] || return 0
  validate_executable "$target"
  tool_names+=("$name")
  tool_targets+=("$target")
  tool_smoke+=("$smoke")
}

collect_tools() {
  local manifest="$1" entries formula tool suffix found index formula_prefix name
  local -a additional=()
  tool_names=()
  tool_targets=()
  tool_smoke=()
  entries="$(brew_owner bundle list --brews --file="$manifest")" ||
    fail "Cannot list the formulae in $manifest. Correct the checkout Brewfile and rerun apply."
  while IFS= read -r formula; do
    formula="${formula#homebrew/core/}"
    case "$formula" in
      gcc)
        found=false
        for tool in "$prefix/opt/gcc/bin"/gcc-[0-9]*; do
          exists "$tool" || continue
          suffix="${tool##*-}"
          [[ "$suffix" != *[!0-9]* ]] || continue
          record_tool "$tool"
          record_tool "$prefix/opt/gcc/bin/g++-$suffix"
          found=true
        done
        "$found" ||
          fail "Versioned GCC executables are missing under $prefix/opt/gcc. Repair GCC and rerun apply."
        for tool in gcc g++; do
          if exists "$prefix/opt/gcc/bin/$tool"; then
            record_tool "$prefix/opt/gcc/bin/$tool"
          fi
        done
        ;;
      llvm)
        for tool in clang clang++ clangd; do
          record_tool "$prefix/opt/llvm/bin/$tool"
        done
        ;;
      cmake | ninja | stow | gdb) record_tool "$prefix/opt/$formula/bin/$formula" ;;
      '') ;;
      *) additional+=("$formula") ;;
    esac
  done <<<"$entries"

  # Keep the starter commands on collisions, then take the first formula in manifest order.
  for ((index = 0; index < ${#additional[@]}; index++)); do
    formula="${additional[$index]}"
    formula_prefix="$prefix/opt/${formula##*/}"
    if [[ ! -d "$formula_prefix" ]]; then
      formula_prefix="$(brew_owner --prefix --installed "$formula")" ||
        fail "Cannot locate installed formula $formula. Repair its installation and rerun apply."
    fi
    [[ "$formula_prefix" == "$prefix/opt/"* ]] ||
      fail "$formula reports installation at $formula_prefix. Restore it under $prefix/opt and rerun apply."
    for tool in "$formula_prefix"/bin/* "$formula_prefix"/sbin/*; do
      [[ -f "$tool" && -x "$tool" ]] || continue
      name="${tool##*/}"
      [[ "$name" != *[!A-Za-z0-9._+-]* ]] || continue
      record_tool "$tool" no
    done
  done
}

verify_tools() {
  local directory="$1" index name link version entry
  for ((index = 0; index < ${#tool_names[@]}; index++)); do
    name="${tool_names[$index]}"
    link="$directory/$name/$name"
    [[ -L "$link" && "$(readlink "$link")" == "${tool_targets[$index]}" ]] ||
      fail "Incorrect executable link at $link. Rerun apply to rebuild the published links."
    if [[ "${tool_smoke[$index]}" == yes ]]; then
      version="$(as_owner "$link" --version)" ||
        fail "$link failed its version check. Repair the formula and rerun apply."
      printf '%s: %s\n' "$name" "${version%%$'\n'*}"
    fi
  done
  for entry in "$directory"/* "$directory"/.[!.]* "$directory"/..?*; do
    exists "$entry" || continue
    name="${entry##*/}"
    [[ " ${tool_names[*]-} " == *" $name "* ]] ||
      fail "Unexpected tool directory $entry. Rerun apply to rebuild the published links."
  done
}

publish() {
  local index name entry
  ensure_directory "$tools_dir" 0 0755
  for ((index = 0; index < ${#tool_names[@]}; index++)); do
    name="${tool_names[$index]}"
    ensure_directory "$tools_dir/$name" 0 0755
    platform_replace_link "$stage/tools/$name/$name" "$tools_dir/$name/$name" ||
      fail "Cannot publish $tools_dir/$name/$name. Restore write access and retry apply."
  done
  for entry in "$tools_dir"/* "$tools_dir"/.[!.]* "$tools_dir"/..?*; do
    exists "$entry" || continue
    name="${entry##*/}"
    if [[ " ${tool_names[*]-} " != *" $name "* ]]; then
      if ! { rm -f -- "$entry/$name" && rmdir "$entry"; }; then
        fail "Cannot remove stale command directory $entry. Clear the conflict and retry apply."
      fi
    fi
  done
  mv -f "$stage/Brewfile" "$admin_dir/Brewfile" ||
    fail "Cannot publish $admin_dir/Brewfile. Restore write access and retry apply."
  if [[ "$platform" == Linux && ! -f "$admin_dir/.bootstrap-tools-ready" ]]; then
    mv -f "$stage/.bootstrap-tools-ready" "$admin_dir/.bootstrap-tools-ready" ||
      fail "Cannot record verified Git and curl in $admin_dir. Restore write access and retry apply."
  fi
  mv -f "$stage/env.sh" "$admin_dir/env.sh" ||
    fail "Cannot publish $admin_dir/env.sh. Restore write access and retry apply."
}

cleanup() {
  if [[ -n "$stage" ]]; then
    rm -rf -- "$stage"
  fi
}

report_versions() {
  local diff_status=0
  brew_owner list --formula --versions | sort >"$stage/after" ||
    fail 'Cannot read installed Homebrew versions after apply. Repair the prefix and rerun apply.'
  printf '\nInstalled formula version changes\n'
  diff -u "$stage/before" "$stage/after" || diff_status=$?
  case "$diff_status" in
    0) printf 'None\n' ;;
    1) ;;
    *) fail "Cannot compare Homebrew versions in $stage. Check staging access and retry apply." ;;
  esac
}

apply() {
  local status=0 index name needs_bootstrap=yes candidate
  local lock_file="$system_etc/.homebrew-shared.lock"
  if ! exists "$lock_file"; then
    (
      # mktemp creates mode 0600, and a hard link preserves a concurrent apply's lock.
      candidate="$(mktemp "$lock_file.XXXXXXXX")" ||
        fail "Cannot stage lock file $lock_file. Restore write access and retry apply."
      trap 'rm -f -- "$candidate"' EXIT
      [[ "$platform" != Darwin ]] || chmod -N "$candidate"
      ln -n "$candidate" "$lock_file" 2>/dev/null || exists "$lock_file" ||
        fail "Cannot create lock file $lock_file. Restore write access and retry apply."
    )
  fi
  [[ -f "$lock_file" && ! -L "$lock_file" ]] ||
    fail "Invalid lock file $lock_file. Move the conflicting entry aside and retry apply."
  check_mode "$lock_file" 0
  platform_acl "$lock_file" no 0 ''
  [[ "$platform" != Darwin ]] || chmod -N "$lock_file" ||
    fail "Cannot clear the ACL on $lock_file. Repair the lock file and retry apply."
  if ! { chmod 0600 "$lock_file" && exec 9>>"$lock_file"; }; then
    fail "Cannot open lock $lock_file. Repair its permissions and retry apply."
  fi
  platform_lock || fail 'Another shared Homebrew apply is in progress. Wait for it to finish and retry.'
  validate_state
  [[ -f "$script_dir/Brewfile" && -f "$script_dir/env.sh" ]] ||
    fail "Brewfile or env.sh is missing from $script_dir. Restore the checkout and retry apply."
  platform_owner_tools bootstrap

  if [[ -z "$owner_uid" ]]; then
    platform_create_account ||
      fail "Cannot create account $owner. Resolve the system account error and retry apply."
    validate_state
  fi
  platform_prepare_home
  platform_preflight

  if [[ -f "$admin_dir/.bootstrap-complete" ]]; then
    verify_brew_prefix
    needs_bootstrap=no
  elif [[ ! -d "$admin_dir" ]] && exists "$prefix/bin/brew"; then
    verify_brew_prefix
    brew_owner --version ||
      fail "Homebrew at $prefix failed its version check. Repair it as $owner and retry apply."
    # Publish the directory and the reuse marker together before staging.
    if ! {
      stage="$(mktemp -d "$system_etc/.homebrew-shared.XXXXXXXX")" &&
        install -m 0644 /dev/null "$stage/.bootstrap-complete" &&
        chmod 0755 "$stage" && mv "$stage" "$admin_dir"
    }; then
      fail "Cannot mark $prefix managed. Restore write access under $system_etc and retry apply."
    fi
    stage=''
    printf 'Using the existing Homebrew at %s.\n' "$prefix"
    needs_bootstrap=no
  fi

  ensure_directory "$admin_dir" 0 0755
  if ! {
    stage="$(mktemp -d "$admin_dir/.apply.XXXXXXXX")" && chmod 0755 "$stage" &&
      install -m 0644 "$script_dir/Brewfile" "$stage/Brewfile" &&
      install -m 0644 "$script_dir/env.sh" "$stage/env.sh"
  }; then
    fail "Cannot stage Brewfile and env.sh in $admin_dir. Restore write access and retry apply."
  fi
  ensure_directory "${prefix%/*}" 0 0755
  ensure_directory "$prefix" "$owner_uid" 0755 "$owner_gid"
  as_owner /bin/test -w "$prefix" ||
    fail "$prefix is unwritable by $owner. Restore owner write permission and retry apply."

  if [[ "$needs_bootstrap" == yes ]]; then
    as_owner "$owner_curl" -q -fsSL --proto '=https' --proto-redir '=https' \
      --connect-timeout 15 --max-time 120 "$installer_url" >"$stage/install.sh" ||
      fail 'Cannot download the official Homebrew installer. Restore HTTPS access and retry apply.'
    as_owner /bin/bash "$stage/install.sh" ||
      fail "The official Homebrew installer failed as $owner with sudo disabled. Fix the installer error and retry apply."
    validate_prefix_write_paths "$prefix"
    check_tree "$prefix" "$owner_uid" "$trusted_gid"
    verify_brew_prefix
    install -m 0644 /dev/null "$admin_dir/.bootstrap-complete" ||
      fail "Cannot mark the installer complete in $admin_dir. Restore write access and retry apply."
  fi
  brew_owner list --formula --versions | sort >"$stage/before" ||
    fail "Cannot read installed Homebrew versions at $prefix. Repair Brew and retry apply."
  brew_owner bundle install --no-upgrade --file="$stage/Brewfile" || status=$?
  report_versions
  ((status == 0)) || fail "Homebrew Bundle failed (exit $status). Resolve the error and retry apply."

  check_tree "$prefix" "$owner_uid" "$trusted_gid"
  if [[ "$platform" == Linux ]]; then
    platform_owner_tools brewed
    platform_verify_owner_tools
    if [[ ! -f "$admin_dir/.bootstrap-tools-ready" ]]; then
      platform_verify_owner_https
      install -m 0644 /dev/null "$stage/.bootstrap-tools-ready" ||
        fail "Cannot stage the Git and curl verification marker. Restore write access and retry apply."
    fi
  fi
  brew_owner bundle check --no-upgrade --verbose --file="$stage/Brewfile" ||
    fail 'The new Brewfile has missing installed entries. Resolve the Bundle error and retry apply.'
  collect_tools "$stage/Brewfile"
  mkdir "$stage/tools" || fail "Cannot stage command directories in $stage. Retry apply."
  for ((index = 0; index < ${#tool_names[@]}; index++)); do
    name="${tool_names[$index]}"
    if ! { mkdir "$stage/tools/$name" && ln -s "${tool_targets[$index]}" "$stage/tools/$name/$name"; }; then
      fail "Cannot stage the $name executable link. Restore write access and retry apply."
    fi
  done
  verify_tools "$stage/tools"
  publish
  printf '\nPublished developer configuration in %s\n' "$admin_dir"
}

check() {
  validate_state
  [[ -n "$owner_uid" && -d "$owner_home" ]] ||
    fail "Missing account or home for $owner. Run 'sudo ./setup/homebrew-shared/manage.sh apply'."
  check_file "$admin_dir/.bootstrap-complete"
  check_file "$admin_dir/Brewfile"
  check_file "$admin_dir/env.sh"
  cmp -s "$script_dir/Brewfile" "$admin_dir/Brewfile" ||
    fail 'Published Brewfile differs from the checkout. Run apply to update it.'
  cmp -s "$script_dir/env.sh" "$admin_dir/env.sh" ||
    fail 'Published env.sh differs from the checkout. Run apply to update it.'
  check_directory "$tools_dir" 0 '' rx
  if [[ "$platform" == Linux ]]; then
    check_file "$admin_dir/.bootstrap-tools-ready"
  fi
  platform_owner_tools brewed
  if [[ "$platform" == Linux ]]; then
    platform_verify_owner_tools
  fi
  verify_brew_prefix
  brew_owner --version ||
    fail "Homebrew at $prefix failed its version check. Repair it as $owner and rerun check."
  brew_owner bundle check --no-upgrade --verbose --file="$admin_dir/Brewfile" ||
    fail 'The published Brewfile has missing installed entries. Rerun apply to install them.'
  collect_tools "$admin_dir/Brewfile"
  verify_tools "$tools_dir"
  printf '\nInstalled formula versions\n'
  brew_owner list --formula --versions ||
    fail "Cannot list installed versions at $prefix. Repair Brew and rerun check."
}

main() {
  if [[ $# != 1 || ("$1" != plan && "$1" != apply && "$1" != check) ]]; then
    printf 'Usage: %s {plan|apply|check}\n' "${0##*/}" >&2
    exit 2
  fi
  export PATH=/usr/bin:/bin:/usr/sbin:/sbin LC_ALL=C
  umask 022
  action="$1"

  script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
  # shellcheck source=./paths.sh
  source "$script_dir/paths.sh" ||
    fail "Cannot load $script_dir/paths.sh. Restore the checkout and retry."
  platform="$(uname -s)"
  architecture="$(uname -m)"
  case "$platform" in
    Darwin)
      # shellcheck source=./macos.sh
      source "$script_dir/macos.sh"
      ;;
    Linux)
      # shellcheck source=./linux.sh
      source "$script_dir/linux.sh"
      ;;
    *) fail "Platform $platform is unsupported. Run on Linux or Apple Silicon macOS." ;;
  esac
  platform_init
  global_bin=/usr/local/bin
  admin_dir="$system_etc/homebrew-shared"
  tools_dir="$admin_dir/tools"
  installer_url=https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh
  stage=''
  trap cleanup EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM
  printf 'Host: %s (%s %s)\nOwner: %s\nPrefix: %s\n' \
    "$(uname -n)" "$platform" "$architecture" "$owner" "$prefix"
  if [[ "$1" != plan ]]; then
    ((EUID == 0)) || fail "$1 requires root. Run 'sudo ./setup/homebrew-shared/manage.sh $1'."
    require_command sudo
  fi
  validate_admin_parent
  validate_global_paths

  local status=0
  case "$1" in
    plan)
      (platform_prerequisites) || status=1
      printf 'Planned actions if the ownership and permission checks pass\n'
      if id -u "$owner" >/dev/null 2>&1; then
        printf 'Dedicated account exists: %s\n' "$owner"
      else
        printf 'Would create the dedicated account: %s\n' "$owner"
      fi
      if [[ ! -f "$admin_dir/.bootstrap-complete" ]]; then
        if [[ ! -d "$admin_dir" && -x "$prefix/bin/brew" ]]; then
          printf 'Would verify and reuse the existing Homebrew at %s.\n' "$prefix"
        else
          printf 'Would prepare %s and run the official installer as %s.\n' "$prefix" "$owner"
        fi
      fi
      printf 'Would stage the repository Brewfile, install missing entries, verify, and publish to %s.\n' \
        "$admin_dir"
      validate_state
      platform_owner_tools bootstrap
      return "$status"
      ;;
    apply)
      platform_prerequisites
      apply
      ;;
    check) check ;;
  esac
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  main "$@"
fi
