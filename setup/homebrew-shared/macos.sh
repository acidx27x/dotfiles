#!/bin/bash

# Sourced by manage.sh, which provides the shared account and CLI state.
# shellcheck disable=SC2034,SC2154

platform_init() {
  owner=macbrew
  owner_home=/Users/macbrew
  prefix=/opt/homebrew
  system_etc=/private/etc
  owner_path=/usr/bin:/bin:/usr/sbin:/sbin
}

platform_prerequisites() {
  [[ "$architecture" == arm64 ]] || fail 'Shared Homebrew on macOS requires Apple Silicon.'
  xcode-select --print-path || fail 'Install and select the Xcode Command Line Tools first.'
  require_command lockf
  if [[ -e "$system_etc/paths.d/homebrew" || -L "$system_etc/paths.d/homebrew" ]]; then
    printf '%s\n' 'Existing /etc/paths.d/homebrew can expose the shared prefix in ordinary login shells.'
  fi
  printf '%s\n' 'Apply will test the selected developer tools as macbrew.'
}

platform_account() {
  local account_record
  account_record="$(dscl . -read "/Users/$owner" NFSHomeDirectory)" ||
    fail "Cannot inspect local account $owner."
  [[ "$account_record" == "NFSHomeDirectory: $owner_home" ]] ||
    fail "Account $owner must use $owner_home as its home."
  # With staff, the Homebrew installer leaves the prefix group permissions read-only.
  [[ "$(id -gn "$owner")" == staff ]] || fail "The primary group of $owner must be staff."
}

platform_create_account() {
  local record="/Users/$owner" users uid staff_gid
  users="$(dscl . -list /Users UniqueID)" || fail 'Cannot list local macOS users.'
  uid="$(awk '$NF >= 501 && $NF < 65534 && $NF >= max { max = $NF + 1 }
    END { print (max ? max : 501) }' <<<"$users")"
  staff_gid="$(dscl . -read /Groups/staff PrimaryGroupID | awk '{ print $2 }')" ||
    fail 'Cannot read the staff group.'
  if ! {
    dscl . -create "$record" UniqueID "$uid" &&
      dscl . -create "$record" PrimaryGroupID "$staff_gid" &&
      dscl . -create "$record" RealName 'Shared Homebrew owner' &&
      dscl . -create "$record" NFSHomeDirectory "$owner_home" &&
      dscl . -create "$record" UserShell /usr/bin/false &&
      dscl . -create "$record" IsHidden 1 &&
      dscl . -create "$record" Password '*'
  }; then
    dscl . -delete "$record"
    fail "Could not create $owner."
  fi
}

platform_prepare_home() {
  ensure_directory "$owner_home" "$owner_uid" 0700 "$owner_gid"
}

platform_preflight() {
  as_owner /usr/bin/xcrun clang --version ||
    fail "The selected Xcode developer tools cannot run as $owner."
  printf 'int main(void) { return 0; }\n' |
    as_owner /usr/bin/xcrun clang -x c - -o /dev/null ||
    fail "The selected Xcode developer tools cannot build and link a program as $owner."
}

platform_stat() {
  stat -f '%u %g %Lp' "$1"
}

platform_acl() {
  local path="$1" recursive="$2" access="${5:-}" grants
  if [[ "$recursive" == yes ]]; then
    grants="$(find "$path" -acl -exec ls -led {} +)" || fail "Cannot read ACLs under $path."
  else
    grants="$(ls -led "$path")" || fail "Cannot read ACLs on $path."
  fi
  if printf '%s\n' "$grants" |
    awk -v access="$access" '
      /^[[:space:]]+[0-9]+: .* allow / &&
        /[ ,](write|append|add_file|add_subdirectory|delete|delete_child|writeattr|writeextattr|writesecurity|chown)([ ,]|$)/ {
          print
          found = 1
      }
      /^[[:space:]]+[0-9]+: .* deny / &&
        ((access ~ /r/ && /[ ,](read|list|readattr)([ ,]|$)/) ||
         (access ~ /x/ && /[ ,](execute|search|readattr)([ ,]|$)/)) {
          print
          found = 1
      }
      END { exit !found }
    '; then
    fail "Conflicting ACL entries under $path."
  fi
}

platform_lock() {
  lockf -s -t 0 9
}

platform_replace_link() {
  mv -fh -- "$1" "$2"
}
