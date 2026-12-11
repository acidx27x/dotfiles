#!/bin/bash

# Sourced by manage.sh, which provides the shared account and CLI state.
# shellcheck disable=SC2034,SC2154

platform_init() {
  owner=macbrew
  owner_home=/Users/macbrew
  prefix=/opt/homebrew
  system_etc=/private/etc
  owner_path=/usr/bin:/bin:/usr/sbin:/sbin
  owner_curl=/usr/bin/curl
}

platform_prerequisites() {
  [[ "$architecture" == arm64 ]] ||
    fail "macOS architecture $architecture is unsupported. Run from a native arm64 shell on Apple Silicon."
  xcode-select --print-path ||
    fail "No Xcode developer tools are selected. Run 'xcode-select --install' or select an installed Xcode."
  command -v lockf >/dev/null || require_command /usr/bin/perl
  if [[ -f "$system_etc/paths.d/homebrew" ]] &&
    grep -Fxq "$prefix/bin" "$system_etc/paths.d/homebrew"; then
    printf 'homebrew-shared: Warning: %s may add shared Homebrew to login PATH. %s\n' \
      "$system_etc/paths.d/homebrew" \
      'Provisioning can continue. Ask the administrator to review that file before enabling shared access.' >&2
  fi
  printf '%s\n' 'Apply will test the selected developer tools as macbrew.'
}

platform_owner_tools() { :; }

platform_account() {
  local account_record
  account_record="$(dscl . -read "/Users/$owner" NFSHomeDirectory)" ||
    fail "Cannot inspect local account $owner. Restore its Directory Services record and retry."
  [[ "$account_record" == "NFSHomeDirectory: $owner_home" ]] ||
    fail "Account $owner has the wrong home. Set NFSHomeDirectory to $owner_home and retry."
  # With staff, the Homebrew installer leaves the prefix group permissions read-only.
  [[ "$(id -gn "$owner")" == staff ]] ||
    fail "The primary group of $owner is incorrect. Set it to staff and retry."
}

platform_create_account() {
  local record="/Users/$owner" users uid staff_gid
  users="$(dscl . -list /Users UniqueID)" ||
    fail 'Cannot list local macOS users. Repair Directory Services and retry apply.'
  uid="$(awk '$NF >= 501 && $NF < 65534 && $NF >= max { max = $NF + 1 }
    END { print (max ? max : 501) }' <<<"$users")"
  staff_gid="$(dscl . -read /Groups/staff PrimaryGroupID | awk '{ print $2 }')" ||
    fail 'Cannot read the staff group. Restore the local staff group and retry apply.'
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
    fail "Cannot create account $owner. Resolve the Directory Services error and retry apply."
  fi
}

platform_prepare_home() {
  ensure_directory "$owner_home" "$owner_uid" 0700 "$owner_gid"
}

platform_preflight() {
  as_owner /usr/bin/xcrun clang --version ||
    fail "The selected Xcode tools cannot run as $owner. Repair them and retry apply."
  printf 'int main(void) { return 0; }\n' |
    as_owner /usr/bin/xcrun clang -x c - -o /dev/null ||
    fail "The selected Xcode tools cannot link as $owner. Repair them and retry apply."
}

platform_stat() {
  stat -f '%u %g %Lp' "$1"
}

platform_acl() {
  local path="$1" recursive="$2" access="${5:-}" grants
  if [[ "$recursive" == yes ]]; then
    grants="$(find "$path" -acl -exec ls -led {} +)" ||
      fail "Cannot read ACLs under $path. Restore access and retry."
  else
    grants="$(ls -led "$path")" || fail "Cannot read ACLs on $path. Restore access and retry."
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
    ' >&2; then
    fail "Conflicting ACL entries under $path. Correct the entries listed above and retry."
  fi
}

platform_lock() {
  local status=0
  lockf -s -t 0 9 2>/dev/null || status=$?
  if ((status == 64 || status == 127)); then
    # Older macOS versions lack descriptor-mode lockf. Keep the manager's descriptor locked.
    require_command /usr/bin/perl
    status=0
    # shellcheck disable=SC2016
    /usr/bin/perl -T -MFcntl=:flock -MErrno=EWOULDBLOCK -e '
      open my $lock, ">&=", 9 or die "Cannot open the lock descriptor: $!\n";
      exit 0 if flock($lock, LOCK_EX | LOCK_NB);
      exit 75 if $! == EWOULDBLOCK;
      die "Cannot lock the descriptor: $!\n";
    ' || status=$?
  fi
  case "$status" in
    0) return 0 ;;
    75) return 1 ;;
    *)
      fail "Cannot acquire the shared Homebrew apply lock (exit $status). Repair lockf or system Perl and retry apply."
      ;;
  esac
}

platform_replace_link() {
  mv -fh -- "$1" "$2"
}
