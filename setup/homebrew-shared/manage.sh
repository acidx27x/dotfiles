#!/bin/bash

set -euo pipefail

fail() {
  printf 'homebrew-shared: %s\n' "$*" >&2
  exit 1
}

require_command() {
  command -v "$1" >/dev/null || fail "Required command unavailable: $1"
}

check_mode() {
  local path="$1" uid="$2" allowed_gid="${3:-}" fields mode
  local actual_uid actual_gid
  fields="$(platform_stat "$path")" || fail "Cannot stat $path."
  read -r actual_uid actual_gid mode <<<"$fields"
  [[ "$actual_uid" == "$uid" ]] || fail "Ownership conflict at $path (UID $actual_uid, expected $uid)."
  if (((8#$mode & 0002) != 0)) ||
    { (((8#$mode & 0020) != 0)) && [[ "$actual_gid" != "$allowed_gid" ]]; }; then
    fail "Untrusted write permissions at $path (mode $mode)."
  fi
}

check_directory() {
  local path="$1" uid="$2" gid="${3:-}" access="${4-x}" fields mode
  [[ -d "$path" && ! -L "$path" ]] || fail "Expected a real directory at $path."
  check_mode "$path" "$uid" "$gid"
  platform_acl "$path" no "$uid" "$gid" "$access"
  if [[ -n "$access" ]]; then
    fields="$(platform_stat "$path")"
    mode="${fields##* }"
    (((8#$mode & 0001) == 0001)) || fail "Directory must be traversable by developers: $path"
    if [[ "$access" == rx ]]; then
      (((8#$mode & 0004) == 0004)) || fail "Directory must be readable by developers: $path"
    fi
  fi
}

check_file() {
  local path="$1" fields mode
  [[ -f "$path" && ! -L "$path" ]] || fail "Expected a regular file at $path."
  check_mode "$path" 0
  platform_acl "$path" no 0 '' r
  fields="$(platform_stat "$path")"
  mode="${fields##* }"
  (((8#$mode & 0004) == 0004)) || fail "File must be readable by developers: $path"
}

exists() {
  [[ -e "$1" || -L "$1" ]]
}

ensure_directory() {
  local path="$1" uid="$2" mode="$3" gid="${4:-}"
  exists "$path" && return 0
  if [[ -n "$gid" ]]; then
    install -d -o "$uid" -g "$gid" -m "$mode" "$path"
  else
    install -d -o "$uid" -m "$mode" "$path"
  fi
}

check_tree() {
  local path="$1" uid="$2" gid="${3:-}" conflict
  local -a group_mode=(-perm -0020)
  [[ -z "$gid" ]] || group_mode+=('!' -group "$gid")
  conflict="$(find "$path" \( ! -user "$uid" -o \
    \( ! -type l \( -perm -0002 -o \( "${group_mode[@]}" \) \) \) -o \
    \( -type f \( -perm -4000 -o -perm -2000 \) \) \) -print -quit)" ||
    fail "Cannot inspect files under $path."
  [[ -z "$conflict" ]] || fail "Ownership or permission conflict at $conflict."
  platform_acl "$path" yes "$uid" "$gid"
}

validate_admin_parent() {
  check_directory / 0
  if [[ "$platform" == Darwin ]]; then
    [[ -L /etc && /etc -ef "$system_etc" ]] || fail 'Unexpected macOS /etc location.'
    check_directory /private 0
  fi
  check_directory "$system_etc" 0
}

validate_state() {
  local entry groups child
  owner_uid=''
  owner_gid=''
  trusted_gid=''
  if owner_uid="$(id -u "$owner" 2>/dev/null)"; then
    owner_gid="$(id -g "$owner")"
    [[ "$owner_uid" != 0 && "$owner_gid" != 0 ]] || fail "$owner must be a non-root account."
    groups=" $(id -Gn "$owner") "
    case "$groups" in
      *' admin '* | *' wheel '* | *' sudo '* | *' root '*)
        fail "$owner belongs to an administrator group."
        ;;
    esac
    platform_account
    if [[ "${action:-}" != plan ]] && ((EUID == 0)) &&
      sudo -n -l -U "$owner" >/dev/null 2>&1; then
      fail "$owner has sudo privileges."
    fi
    [[ "$platform" != Linux ]] || trusted_gid="$owner_gid"
  fi

  if exists /opt; then
    check_directory /opt 0
  fi
  if [[ "$platform" == Linux ]]; then
    check_directory /home 0
    if exists /opt/bootstrap; then
      check_directory /opt/bootstrap 0
      if exists /opt/bootstrap/bin; then
        check_directory /opt/bootstrap/bin 0
        check_tree /opt/bootstrap 0
        for entry in /opt/bootstrap/bin/*; do
          if [[ -L "$entry" && -x "$entry" && ! -d "$entry" ]]; then
            validate_executable "$entry" /opt/bootstrap
          fi
        done
      fi
    fi
  else
    check_directory /Users 0
  fi

  if exists "$owner_home"; then
    [[ -n "$owner_uid" ]] || fail "Existing home $owner_home has no dedicated account."
    if [[ "$platform" == Linux ]]; then
      check_directory "$owner_home" "$owner_uid" "$trusted_gid"
    else
      check_directory "$owner_home" "$owner_uid" '' ''
    fi
  fi
  if exists "$prefix"; then
    [[ -n "$owner_uid" ]] ||
      fail "Existing prefix $prefix has no dedicated account; review its ownership."
    check_directory "$prefix" "$owner_uid" "$trusted_gid"
    check_tree "$prefix" "$owner_uid" "$trusted_gid"
  fi

  if exists "$admin_dir"; then
    check_directory "$admin_dir" 0 '' rx
    for entry in Brewfile env.sh .bootstrap-complete; do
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
            fail "Unexpected entry in command directory: $child"
        done
      done
    fi
  fi
}

as_owner() (
  cd /usr
  sudo -n -u "$owner" -- /usr/bin/env -i \
    HOME="$owner_home" USER="$owner" LOGNAME="$owner" PATH="$owner_path" LC_ALL=C \
    HOMEBREW_GIT_PATH="${owner_git:-}" HOMEBREW_CURL_PATH="${owner_curl:-}" \
    NONINTERACTIVE=1 HOMEBREW_NO_SUDO=1 HOMEBREW_NO_AUTO_UPDATE=1 \
    HOMEBREW_NO_INSTALL_CLEANUP=1 HOMEBREW_NO_ANALYTICS=1 "$@"
)

brew_owner() {
  as_owner "$prefix/bin/brew" "$@"
}

verify_brew_prefix() {
  local actual
  validate_executable "$prefix/bin/brew"
  actual="$(brew_owner --prefix)" || fail 'The Homebrew prefix cannot be read.'
  [[ "$actual" == "$prefix" ]] || fail "Unexpected brew --prefix: $actual"
}

# Follow each component without allowing a link to refer outside the audited prefix.
validate_executable() {
  local path="$1" boundary="${2:-$prefix}" remaining directory component link fields mode
  local depth=0
  [[ "$path" == "$boundary/"* ]] || fail "Executable is outside $boundary: $path"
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
        [[ "$directory" != "$boundary" ]] || fail "Executable link escapes $boundary: $path"
        directory="${directory%/*}"
        continue
        ;;
    esac
    if [[ -L "$directory/$component" ]]; then
      ((++depth <= 40)) || fail "Too many executable symlink hops: $path"
      link="$(readlink "$directory/$component")"
      if [[ "$link" == "$boundary/"* ]]; then
        directory="$boundary"
        link="${link#"$boundary/"}"
      elif [[ "$link" == /* ]]; then
        fail "Executable link escapes $boundary: $path"
      fi
      remaining="$link${remaining:+/$remaining}"
    else
      directory="$directory/$component"
      fields="$(platform_stat "$directory")" || fail "Broken executable link: $path"
      mode="${fields##* }"
      (((8#$mode & 0001) == 0001)) || fail "Developer execute permission missing at $directory."
      platform_acl "$directory" no "$owner_uid" "$trusted_gid" x
    fi
  done
  [[ -f "$directory" && -x "$directory" ]] || fail "Missing executable target for $path."
  (((8#$mode & 0004) == 0004)) || fail "Developer read permission missing at $directory."
  platform_acl "$directory" no "$owner_uid" "$trusted_gid" r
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
    fail "Cannot list the formulae in $manifest."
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
        "$found" || fail "Versioned GCC executables missing under $prefix/opt/gcc."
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
        fail "Cannot locate installed formula $formula."
    fi
    [[ "$formula_prefix" == "$prefix/opt/"* ]] ||
      fail "Unexpected installation path for $formula: $formula_prefix"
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
      fail "Incorrect executable link at $link."
    if [[ "${tool_smoke[$index]}" == yes ]]; then
      version="$(as_owner "$link" --version)" || fail "Version check failed for $link."
      printf '%s: %s\n' "$name" "${version%%$'\n'*}"
    fi
  done
  for entry in "$directory"/* "$directory"/.[!.]* "$directory"/..?*; do
    exists "$entry" || continue
    name="${entry##*/}"
    [[ " ${tool_names[*]-} " == *" $name "* ]] || fail "Unexpected tool directory: $entry"
  done
}

publish() {
  local index name entry
  ensure_directory "$tools_dir" 0 0755
  for ((index = 0; index < ${#tool_names[@]}; index++)); do
    name="${tool_names[$index]}"
    ensure_directory "$tools_dir/$name" 0 0755
    platform_replace_link "$stage/tools/$name/$name" "$tools_dir/$name/$name"
  done
  for entry in "$tools_dir"/* "$tools_dir"/.[!.]* "$tools_dir"/..?*; do
    exists "$entry" || continue
    name="${entry##*/}"
    if [[ " ${tool_names[*]-} " != *" $name "* ]]; then
      rm -f -- "$entry/$name"
      rmdir "$entry"
    fi
  done
  mv -f "$stage/Brewfile" "$admin_dir/Brewfile"
  mv -f "$stage/env.sh" "$admin_dir/env.sh"
}

cleanup() {
  if [[ -n "$stage" ]]; then
    rm -rf -- "$stage"
  fi
}

report_versions() {
  local diff_status=0
  brew_owner list --formula --versions | sort >"$stage/after" ||
    fail 'Cannot read installed Homebrew versions after apply.'
  printf '\nInstalled formula version changes\n'
  diff -u "$stage/before" "$stage/after" || diff_status=$?
  case "$diff_status" in
    0) printf 'None\n' ;;
    1) ;;
    *) fail 'Cannot compare installed Homebrew versions.' ;;
  esac
}

apply() {
  local status=0 index name needs_bootstrap=yes
  local lock_file="$system_etc/.homebrew-shared.lock"
  if exists "$lock_file"; then
    [[ -f "$lock_file" && ! -L "$lock_file" ]] || fail "Invalid lock file: $lock_file"
    check_mode "$lock_file" 0
    platform_acl "$lock_file" no 0 ''
  fi
  exec 9>>"$lock_file"
  platform_lock || fail 'Another shared Homebrew apply is in progress.'
  validate_state
  [[ -f "$script_dir/Brewfile" && -f "$script_dir/env.sh" ]] ||
    fail "Brewfile and env.sh are required in $script_dir."

  if [[ -z "$owner_uid" ]]; then
    platform_create_account || fail "Cannot create account $owner."
    validate_state
  fi
  platform_prepare_home
  platform_preflight

  if [[ -f "$admin_dir/.bootstrap-complete" ]]; then
    verify_brew_prefix
    needs_bootstrap=no
  elif [[ ! -d "$admin_dir" ]] && exists "$prefix/bin/brew"; then
    verify_brew_prefix
    brew_owner --version || fail 'The existing Homebrew failed its version check.'
    printf 'Using the existing Homebrew at %s.\n' "$prefix"
    needs_bootstrap=no
  fi

  ensure_directory "$admin_dir" 0 0755
  stage="$(mktemp -d "$admin_dir/.apply.XXXXXXXX")"
  chmod 0755 "$stage"
  install -m 0644 "$script_dir/Brewfile" "$stage/Brewfile"
  install -m 0644 "$script_dir/env.sh" "$stage/env.sh"
  ensure_directory "${prefix%/*}" 0 0755
  ensure_directory "$prefix" "$owner_uid" 0755 "$owner_gid"

  if [[ "$needs_bootstrap" == yes ]]; then
    as_owner curl -q -fsSL --proto '=https' --proto-redir '=https' \
      --connect-timeout 15 --max-time 120 "$installer_url" >"$stage/install.sh" ||
      fail 'Cannot download the official Homebrew installer.'
    as_owner /bin/bash "$stage/install.sh" || fail 'The official Homebrew installer failed.'
    check_tree "$prefix" "$owner_uid" "$trusted_gid"
    verify_brew_prefix
  fi
  if [[ ! -f "$admin_dir/.bootstrap-complete" ]]; then
    install -m 0644 /dev/null "$admin_dir/.bootstrap-complete"
  fi
  brew_owner list --formula --versions | sort >"$stage/before" ||
    fail 'Cannot read installed Homebrew versions before apply.'
  brew_owner bundle install --no-upgrade --file="$stage/Brewfile" || status=$?
  report_versions
  ((status == 0)) || fail "Homebrew Bundle failed (exit $status). Resolve the error and retry apply."

  brew_owner bundle check --no-upgrade --verbose --file="$stage/Brewfile" ||
    fail 'The new Brewfile is missing installed entries.'
  check_tree "$prefix" "$owner_uid" "$trusted_gid"
  collect_tools "$stage/Brewfile"
  mkdir "$stage/tools"
  for ((index = 0; index < ${#tool_names[@]}; index++)); do
    name="${tool_names[$index]}"
    mkdir "$stage/tools/$name"
    ln -s "${tool_targets[$index]}" "$stage/tools/$name/$name"
  done
  verify_tools "$stage/tools"
  publish
  printf '\nPublished developer configuration in %s\n' "$admin_dir"
}

check() {
  validate_state
  [[ -n "$owner_uid" && -d "$owner_home" ]] || fail "Missing account or home for $owner."
  check_file "$admin_dir/.bootstrap-complete"
  check_file "$admin_dir/Brewfile"
  check_file "$admin_dir/env.sh"
  cmp -s "$script_dir/Brewfile" "$admin_dir/Brewfile" ||
    fail 'Published Brewfile differs from the checkout. Run apply to update it.'
  cmp -s "$script_dir/env.sh" "$admin_dir/env.sh" ||
    fail 'Published env.sh differs from the checkout. Run apply to update it.'
  check_directory "$tools_dir" 0 '' rx
  verify_brew_prefix
  brew_owner --version
  brew_owner bundle check --no-upgrade --verbose --file="$admin_dir/Brewfile" ||
    fail 'The published Brewfile is missing installed entries.'
  collect_tools "$admin_dir/Brewfile"
  verify_tools "$tools_dir"
  printf '\nInstalled formula versions\n'
  brew_owner list --formula --versions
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
    *) fail "Unsupported platform: $platform" ;;
  esac
  platform_init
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
    ((EUID == 0)) || fail "$1 requires root; run it with sudo."
  fi
  validate_admin_parent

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
