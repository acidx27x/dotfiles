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
  check_mode "$path" "$owner_uid" "$trusted_gid"
  platform_acl "$path" no "$owner_uid" "$trusted_gid" r
  fields="$(platform_stat "$path")"
  mode="${fields##* }"
  (((8#$mode & 0004) == 0004)) ||
    fail "Developers cannot read $path. Restore file read permission and retry."
}

exists() {
  [[ -e "$1" || -L "$1" ]]
}

# Even a dangling system link could expose Brew once the prefix has been populated.
validate_global_paths() {
  local path destination
  for path in "$1" "$1/brew" "$2" "$2/homebrew"; do
    destination="$(resolve_destination "$path")" ||
      fail "Cannot resolve $path. Ask the administrator to repair the link and retry."
    case "$destination" in
      "$prefix" | "$prefix/"* | "$owner_home" | "$owner_home/"*)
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

validate_parents() {
  check_directory / 0
  if exists /opt; then
    check_directory /opt 0
  fi
  check_directory "${owner_home%/*}" 0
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
  local entry fields groups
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

  home_pending=no
  if exists "$owner_home"; then
    fields="$(platform_stat "$owner_home")"
    if [[ "${fields%% *}" == 0 ]]; then
      check_directory "$owner_home" 0 '' ''
      if [[ $action == plan && ! -r $owner_home ]]; then
        printf 'Would verify the root-owned home %s is empty before assigning it.\n' "$owner_home"
      else
        entry="$(find "$owner_home" -mindepth 1 -print -quit)" ||
          fail "Cannot inspect $owner_home. Check its permissions and retry."
        [[ -z "$entry" ]] ||
          fail "Root-owned home $owner_home is not empty. Review its contents before apply."
      fi
      home_pending=yes
    elif [[ -z "$owner_uid" ]]; then
      fail "Existing home $owner_home has no dedicated account. Review its ownership before apply."
    elif [[ "$platform" == Linux ]]; then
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

  if exists "$prefix/etc"; then
    check_directory "$prefix/etc" "$owner_uid" "$trusted_gid"
  fi
  if exists "$admin_dir"; then
    check_directory "$admin_dir" "$owner_uid" "$trusted_gid" rx
    for entry in Brewfile env.sh .bootstrap-complete .bootstrap-tools-ready; do
      if exists "$admin_dir/$entry"; then
        check_file "$admin_dir/$entry"
      fi
    done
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
  if [[ "$platform" == Linux && "$owner_path" == "$bootstrap_bin:"* ]]; then
    # Brew needs explicit hints to consider tools outside its system and formula paths.
    as_owner /usr/bin/env HOMEBREW_GIT_PATH="$owner_git" HOMEBREW_CURL_PATH="$owner_curl" \
      "$prefix/bin/brew" "$@"
  else
    as_owner "$prefix/bin/brew" "$@"
  fi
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

smoke_tool() {
  local tool="$1" version
  validate_executable "$tool"
  version="$(as_owner "$tool" --version)" ||
    fail "$tool failed its version check. Repair the formula and rerun apply."
  printf '%s: %s\n' "${tool##*/}" "${version%%$'\n'*}"
}

verify_tools() {
  local manifest="$1" entries formula tool suffix found formula_prefix
  entries="$(brew_owner bundle list --brews --file="$manifest")" ||
    fail "Cannot list the formulae in $manifest. Correct the checkout Brewfile and rerun apply."
  while IFS= read -r formula; do
    formula="${formula#homebrew/core/}"
    case "$formula" in
      gcc)
        found=no
        for tool in "$prefix/opt/gcc/bin"/gcc-[0-9]*; do
          exists "$tool" || continue
          suffix="${tool##*-}"
          [[ "$suffix" != *[!0-9]* ]] || continue
          smoke_tool "$tool"
          smoke_tool "$prefix/opt/gcc/bin/g++-$suffix"
          found=yes
        done
        [[ "$found" == yes ]] ||
          fail "Versioned GCC executables are missing under $prefix/opt/gcc. Repair GCC and rerun apply."
        ;;
      llvm)
        for tool in clang clang++ clangd; do
          smoke_tool "$prefix/opt/llvm/bin/$tool"
        done
        ;;
      binutils)
        smoke_tool "$prefix/opt/binutils/bin/as"
        smoke_tool "$prefix/opt/binutils/bin/ld"
        ;;
      lld) smoke_tool "$prefix/opt/lld/bin/ld.lld" ;;
      cmake | ninja | stow | gdb) smoke_tool "$prefix/opt/$formula/bin/$formula" ;;
      '') ;;
      *)
        formula_prefix="$prefix/opt/${formula##*/}"
        if [[ ! -d "$formula_prefix" ]]; then
          formula_prefix="$(brew_owner --prefix --installed "$formula")" ||
            fail "Cannot locate installed formula $formula. Repair its installation and rerun apply."
        fi
        [[ "$formula_prefix" == "$prefix/opt/"* ]] ||
          fail "$formula reports installation at $formula_prefix. Restore it under $prefix/opt and rerun apply."
        validate_write_paths "$prefix" "$formula_prefix" "$formula_prefix/bin" "$formula_prefix/sbin"
        for tool in "$formula_prefix"/bin/* "$formula_prefix"/sbin/*; do
          [[ -f "$tool" && -x "$tool" ]] || continue
          validate_executable "$tool"
        done
        ;;
    esac
  done <<<"$entries"
}

publish() {
  cmp -s "$stage/Brewfile" "$admin_dir/Brewfile" ||
    as_owner /bin/mv -f "$stage/Brewfile" "$admin_dir/Brewfile" ||
    fail "Cannot publish $admin_dir/Brewfile. Restore write access and retry apply."
  if [[ "$platform" == Linux && ! -f "$admin_dir/.bootstrap-tools-ready" ]]; then
    as_owner /bin/mv -f "$stage/.bootstrap-tools-ready" "$admin_dir/.bootstrap-tools-ready" ||
      fail "Cannot record verified Git and curl in $admin_dir. Restore write access and retry apply."
  fi
  cmp -s "$stage/env.sh" "$admin_dir/env.sh" ||
    as_owner /bin/mv -f "$stage/env.sh" "$admin_dir/env.sh" ||
    fail "Cannot publish $admin_dir/env.sh. Restore write access and retry apply."
}

cleanup() {
  if [[ -n "$stage" ]]; then
    as_owner /bin/rm -rf -- "$stage"
  fi
}

report_versions() {
  local diff_status=0
  brew_owner list --formula --versions | sort | as_owner /usr/bin/tee "$stage/after" >/dev/null ||
    fail 'Cannot read installed Homebrew versions after apply. Repair the prefix and rerun apply.'
  printf '\nInstalled formula version changes\n'
  diff -u "$stage/before" "$stage/after" || diff_status=$?
  case "$diff_status" in
    0) printf 'None\n' ;;
    1) ;;
    *) fail "Cannot compare Homebrew versions in $stage. Check staging access and retry apply." ;;
  esac
}

lock_owner_home() {
  # The root-owned parent keeps the home inode stable across apply and uninstall.
  [[ -d "$owner_home" && ! -L "$owner_home" ]] ||
    fail "$owner_home is missing or is not a real directory. Restore the directory and retry."
  exec 9<"$owner_home" || fail "Cannot open $owner_home for locking. Restore access and retry."
  platform_lock ||
    fail 'Another shared Homebrew apply or uninstall is running. Wait for it to finish and retry.'
}

apply() {
  local status=0 needs_bootstrap=yes directory
  if ! exists "$owner_home"; then
    mkdir -m 0700 "$owner_home" 2>/dev/null || exists "$owner_home" ||
      fail "Cannot create $owner_home. Restore parent directory access and retry apply."
  fi
  lock_owner_home
  validate_state
  [[ -f "$script_dir/Brewfile" && -f "$script_dir/env.sh" ]] ||
    fail "Brewfile or env.sh is missing from $script_dir. Restore the checkout and retry apply."
  platform_owner_tools bootstrap

  if [[ -z "$owner_uid" ]]; then
    platform_create_account ||
      fail "Cannot create account $owner. Resolve the system account error and retry apply."
    validate_state
  fi
  if [[ "$home_pending" == yes ]]; then
    if ! { chmod "$owner_home_mode" "$owner_home" && chown "$owner_uid:$owner_gid" "$owner_home"; }; then
      fail "Cannot prepare $owner_home. Restore write access for the administrator and retry."
    fi
  fi
  # Bundle can fail after Brew is installed but before Linux has verified brewed Git and curl.
  if [[ ! -f "$admin_dir/.bootstrap-complete" ||
    ($platform == Linux && ! -f "$admin_dir/.bootstrap-tools-ready") ]]; then
    platform_preflight
  fi

  if [[ -f "$admin_dir/.bootstrap-complete" ]]; then
    verify_brew_prefix
    needs_bootstrap=no
  elif [[ ! -d "$admin_dir" ]] && exists "$prefix/bin/brew"; then
    verify_brew_prefix
    brew_owner --version ||
      fail "Homebrew at $prefix failed its version check. Repair it as $owner and retry apply."
    printf 'Using the existing Homebrew at %s.\n' "$prefix"
    needs_bootstrap=no
  fi

  ensure_directory "${prefix%/*}" 0 0755
  ensure_directory "$prefix" "$owner_uid" 0755 "$owner_gid"
  as_owner /bin/test -w "$prefix" ||
    fail "$prefix is unwritable by $owner. Restore owner write permission and retry apply."
  for directory in "$prefix/etc" "$admin_dir"; do
    exists "$directory" && continue
    as_owner /usr/bin/install -d -m 0755 "$directory" ||
      fail "Cannot create $directory. Restore owner write access and retry apply."
  done
  if [[ "$needs_bootstrap" == no && ! -f "$admin_dir/.bootstrap-complete" ]]; then
    as_owner /usr/bin/install -m 0644 /dev/null "$admin_dir/.bootstrap-complete" ||
      fail "Cannot record the existing Homebrew installation in $admin_dir. Restore write access and retry apply."
  fi
  if ! {
    stage="$(as_owner /usr/bin/mktemp -d "$admin_dir/.apply.XXXXXXXX")" &&
      as_owner /usr/bin/tee "$stage/Brewfile" <"$script_dir/Brewfile" >/dev/null &&
      as_owner /usr/bin/tee "$stage/env.sh" <"$script_dir/env.sh" >/dev/null &&
      as_owner /bin/chmod 0644 "$stage/Brewfile" "$stage/env.sh"
  }; then
    fail "Cannot stage Brewfile and env.sh in $admin_dir. Restore write access and retry apply."
  fi

  if [[ "$needs_bootstrap" == yes ]]; then
    as_owner "$owner_curl" -q -fsSL --proto '=https' --proto-redir '=https' \
      --connect-timeout 15 --max-time 120 "$installer_url" |
      as_owner /usr/bin/tee "$stage/install.sh" >/dev/null ||
      fail 'Cannot download the official Homebrew installer. Restore HTTPS access and retry apply.'
    as_owner /bin/bash "$stage/install.sh" ||
      fail "The official Homebrew installer failed as $owner with sudo disabled. Fix the installer error and retry apply."
    validate_prefix_write_paths "$prefix"
    check_tree "$prefix" "$owner_uid" "$trusted_gid"
    verify_brew_prefix
    as_owner /usr/bin/install -m 0644 /dev/null "$admin_dir/.bootstrap-complete" ||
      fail "Cannot mark the installer complete in $admin_dir. Restore write access and retry apply."
  fi
  brew_owner list --formula --versions | sort | as_owner /usr/bin/tee "$stage/before" >/dev/null ||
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
      as_owner /usr/bin/install -m 0644 /dev/null "$stage/.bootstrap-tools-ready" ||
        fail "Cannot stage the Git and curl verification marker. Restore write access and retry apply."
    fi
  fi
  brew_owner bundle check --no-upgrade --verbose --file="$stage/Brewfile" ||
    fail 'The new Brewfile has missing installed entries. Resolve the Bundle error and retry apply.'
  verify_tools "$stage/Brewfile"
  publish
  printf '\nDeveloper configuration ready in %s\n' "$admin_dir"
}

uninstall() {
  local marker="$admin_dir/.bootstrap-complete" confirmation mounts remaining owner_path="$PATH"
  lock_owner_home
  [[ -f "$marker" && ! -L "$marker" ]] ||
    fail "Refusing to uninstall $prefix without a regular $marker file."

  printf 'This permanently deletes %s, including all pre-existing packages and data.\n' "$prefix"
  printf 'The %s account, its home and caches outside the prefix will remain.\n' "$owner"
  printf 'Type the full prefix to confirm removal: '
  if ! IFS= read -r confirmation || [[ "$confirmation" != "$prefix" ]]; then
    fail 'Uninstall cancelled. No files were removed.'
  fi

  # Check the live paths after confirmation. A bind mount can share the prefix's device.
  mounts="$(mount)" || fail 'Cannot inspect mounts. Check the system mount table and retry.'
  if [[ "$mounts" == *" on $prefix "* || "$mounts" == *" on $prefix/"* ]]; then
    fail "Refusing to remove a mount at or under $prefix. Unmount it and retry."
  fi
  validate_state
  [[ "$home_pending" == no && -f "$marker" ]] ||
    fail "Cannot verify the dedicated owner and $marker. Inspect the installation and retry."

  # Keep the marker until the tree is empty so an interrupted removal can be retried.
  local -a contents=("$prefix" -xdev -mindepth 1
    ! -path "$prefix/etc" ! -path "$admin_dir" ! -path "$marker")
  if ! as_owner /usr/bin/find "${contents[@]}" -delete ||
    ! remaining="$(as_owner /usr/bin/find "${contents[@]}" -print -quit)" ||
    [[ -n "$remaining" ]]; then
    fail "Removal of $prefix is incomplete. Check write access for $owner and retry uninstall."
  fi
  if ! as_owner /bin/rm -- "$marker" ||
    ! as_owner /bin/rmdir "$admin_dir" "$prefix/etc" ||
    ! rmdir "$prefix"; then
    fail "Cannot finish removing $prefix. Inspect the remaining directories before retrying."
  fi
  printf 'Removed shared Homebrew from %s.\n' "$prefix"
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
  verify_tools "$admin_dir/Brewfile"
  printf '\nInstalled formula versions\n'
  brew_owner list --formula --versions ||
    fail "Cannot list installed versions at $prefix. Repair Brew and rerun check."
}

main() {
  if [[ $# != 1 || ("$1" != plan && "$1" != apply && "$1" != check && "$1" != uninstall) ]]; then
    printf 'Usage: %s {plan|apply|check|uninstall}\n' "${0##*/}" >&2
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
  admin_dir="$prefix/etc/homebrew-shared"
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
  validate_parents
  validate_global_paths /usr/local/bin /etc/paths.d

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
      if [[ "$platform" == Linux ]]; then
        platform_verify_owner_tools || status=1
      fi
      return "$status"
      ;;
    apply)
      platform_prerequisites
      apply
      ;;
    check) check ;;
    uninstall) uninstall ;;
  esac
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  main "$@"
fi
