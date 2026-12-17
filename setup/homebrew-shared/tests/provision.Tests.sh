#!/bin/bash
set -euo pipefail

tests=$(cd -- "$(dirname -- "$0")" && pwd -P)
test_bash=${TEST_BASH:-/bin/bash}
FIXTURE=$(mktemp -d "${TMPDIR:-/tmp}/shared-brew.XXXXXXXX")
FIXTURE=$(cd -- "$FIXTURE" && pwd -P)
export FIXTURE PRIVATE_SENTINEL=must_be_removed
trap 'rm -rf -- "$FIXTURE"' EXIT
repo="$FIXTURE/private checkout"
published="$FIXTURE/prefix/etc/homebrew-shared"
log="$FIXTURE/result"
bootstrap="$FIXTURE/opt/bootstrap/bin"
micromamba="${bootstrap%/*}/micromamba"
mkdir -p "$repo" "$FIXTURE/etc" "$bootstrap" \
  "$FIXTURE/global/bin" "$FIXTURE/system/bin"
chmod 0700 "$repo"
cp "$tests"/../{linux.sh,macos.sh,paths.sh} "$repo/"
sed -e "s|/home/linuxbrew/\.linuxbrew|$FIXTURE/prefix|g" \
  -e "s|/opt/homebrew|$FIXTURE/prefix|g" \
  -e 's|brew_owner=linuxbrew|brew_owner=testbrew|' \
  -e 's|brew_owner=macbrew|brew_owner=testbrew|' \
  -e "s|brew_home=/home/linuxbrew|brew_home=\"$FIXTURE/owner\"|" \
  -e "s|brew_home=/Users/macbrew|brew_home=\"$FIXTURE/owner\"|" "$tests/../env.sh" >"$repo/env.sh"
# Admit the fixture user and use the fixture's paths when the copied script runs.
# shellcheck disable=SC2016
sed -e 's/((EUID == 0))/true/g' \
  -e 's| /usr/local/bin /etc/paths.d| "$FIXTURE/global/bin" "$FIXTURE/etc/paths.d"|' \
  "$tests/../manage.sh" >"$repo/manage.sh"
case $(uname -s) in
  Darwin)
    backend=macos
    ;;
  Linux)
    backend=linux
    FIXTURE_GETFACL=$(type -P getfacl)
    export FIXTURE_GETFACL
    # Keep both the bootstrap and simulated system network probes offline.
    # shellcheck disable=SC2016
    sed 's|^  owner_path=/usr/bin:|  owner_path="$FIXTURE/system/bin":/usr/bin:|' \
      "$tests/../linux.sh" >"$repo/linux.sh"
    ;;
  *)
    echo 'Requires Linux or macOS' >&2
    exit 1
    ;;
esac
cat "$tests/fixtures/platform.sh" >>"$repo/$backend.sh"
if [[ $backend == linux && ${FIXTURE_MACOS_LOCK:-} == 1 ]]; then
  (
    # shellcheck source=/dev/null
    source "$repo/macos.sh"
    declare -f platform_lock
  ) >>"$repo/linux.sh"
fi
write_brewfile() {
  printf 'brew "%s"\n' "$@"
  printf 'brew "gcc"\nbrew "llvm"\n'
  if [[ $backend == linux ]]; then
    printf 'brew "binutils"\nbrew "lld"\nbrew "git"\nbrew "curl"\n'
  fi
}
write_brewfile cmake >"$repo/Brewfile"
cp "$tests/fixtures/brew.sh" "$FIXTURE/brew-template"
cat >"$bootstrap/git" <<'STUB'
#!/bin/bash
case "$1" in
  --version)
    if [[ -e ${0%/*}/old-git ]]; then
      echo 'git version 2.22.0'
    else
      echo 'git version 2.45.0'
    fi
    ;;
  ls-remote) [[ $GIT_TERMINAL_PROMPT == 0 ]] ;;
  *) exit 2 ;;
esac
STUB
cat >"$bootstrap/curl" <<'STUB'
#!/bin/bash
if [[ $1 == --version ]]; then
  if [[ -e ${0%/*}/old-curl ]]; then
    echo 'curl 7.29.0'
  else
    echo 'curl 8.9.0'
  fi
  exit
fi
[[ " $* " != *' --output /dev/null '* ]] || exit 0
# Return the installer contents to the administrator staging the script.
cat <<'INSTALLER'
set -eu
root=${HOME%/*}
[[ -d $root/prefix/etc/homebrew-shared && $PWD == /usr ]]
[[ $NONINTERACTIVE == 1 && $HOMEBREW_NO_SUDO == 1 ]]
echo bootstrap >>"$HOME/installations"
mkdir -p "$root/prefix/bin"
cp "$root/brew-template" "$root/prefix/bin/brew"
[[ ! -e $root/fail-bootstrap ]]
INSTALLER
STUB
chmod +x "$FIXTURE/brew-template" "$bootstrap"/{git,curl}
cp -p "$bootstrap"/{git,curl} "$FIXTURE/system/bin"

run() { "$test_bash" "$repo/manage.sh" "$@" >"$log" 2>&1 || {
  cat "$log" >&2
  return 1
}; }
reject() {
  local status=0
  "$test_bash" "$repo/manage.sh" "$1" >"$log" 2>"$FIXTURE/stderr" || status=$?
  if [[ $status != 1 ]]; then
    echo "Expected $1 to exit 1, got $status" >&2
    cat "$FIXTURE/stderr" >&2
    exit 1
  fi
  local message
  shift
  for message in "$@"; do
    grep -F -- "$message" "$FIXTURE/stderr" >/dev/null || {
      cat "$FIXTURE/stderr" >&2
      exit 1
    }
  done
  [[ $(grep -c '^homebrew-shared:' "$FIXTURE/stderr") == 1 ]]
}

reject_global_brew() {
  local global="$FIXTURE/global/bin"
  printf '#!/bin/sh\necho neighbor\n' >"$global/neighbor"
  chmod 0755 "$global/neighbor"
  ln -s ../../prefix/bin/brew "$global/brew"
  reject apply "$global/brew points to $FIXTURE/prefix/bin/brew" \
    'Ask the administrator to resolve this link'
  [[ $(readlink "$global/brew") == ../../prefix/bin/brew ]]
  [[ $("$global/neighbor") == neighbor ]]
  rm "$global/brew"
}

if [[ $backend == linux ]]; then
  touch "$bootstrap/old-git" "$bootstrap/old-curl"
  status=0
  "$test_bash" "$repo/manage.sh" plan >"$log" 2>"$FIXTURE/stderr" || status=$?
  if [[ $status != 1 ]]; then
    echo "Expected plan with outdated bootstrap tools to exit 1, got $status" >&2
    exit 1
  fi
  grep -F "Git at $bootstrap/git reports git version 2.22.0." "$FIXTURE/stderr" >/dev/null
  grep -F "curl at $bootstrap/curl reports 7.29.0." "$FIXTURE/stderr" >/dev/null
  [[ $(grep -Fc "\"$micromamba\" create" "$FIXTURE/stderr") == 1 ]]
  grep -F 'https://micro.mamba.pm/api/micromamba/linux-' "$FIXTURE/stderr" >/dev/null
  grep -F "sudo install -D -m 0755 \"\$micromamba_tmp/bin/micromamba\" \"$micromamba\"" \
    "$FIXTURE/stderr" >/dev/null
  grep -F -- '--always-copy' "$FIXTURE/stderr" >/dev/null
  grep -F "sudo chmod -R go-w \"${bootstrap%/*}/tools\"" "$FIXTURE/stderr" >/dev/null
  grep -F "'git>=2.30.0' 'curl>=7.41.0'" "$FIXTURE/stderr" >/dev/null
  grep -F "ln -sT ../tools/bin/git \"$bootstrap/git\"" "$FIXTURE/stderr" >/dev/null
  grep -F "ln -sT ../tools/bin/curl \"$bootstrap/curl\"" "$FIXTURE/stderr" >/dev/null
  [[ ! -e $FIXTURE/owner && ! -e $FIXTURE/account && ! -e $FIXTURE/prefix &&
    ! -e $FIXTURE/compiler-preflight ]]
  rm "$bootstrap/old-curl"
  reject plan "Git at $bootstrap/git reports git version 2.22.0." \
    "Install Git 2.30.0 or newer in $bootstrap" \
    "\"$micromamba\" create"
  rm "$bootstrap/old-git"
fi
run plan
reject uninstall "$FIXTURE/owner is missing" <<<"$FIXTURE/prefix"
[[ ! -e $FIXTURE/owner ]]
[[ -z $(ls -A "$FIXTURE/etc") && ! -e $FIXTURE/prefix && ! -e $FIXTURE/account ]]
reject_global_brew
mkdir "$FIXTURE/etc/paths.d"
ln -s ../../prefix/bin "$FIXTURE/etc/paths.d/homebrew"
reject apply "$FIXTURE/etc/paths.d/homebrew points to $FIXTURE/prefix/bin" \
  'Ask the administrator to resolve this link'
[[ $(readlink "$FIXTURE/etc/paths.d/homebrew") == ../../prefix/bin && ! -e $FIXTURE/owner ]]
rm "$FIXTURE/etc/paths.d/homebrew"
rmdir "$FIXTURE/etc/paths.d"
mkdir "$FIXTURE/prefix"
reject apply 'has no dedicated account' 'restore the dedicated owner before apply'
[[ ! -e $published && ! -e $FIXTURE/account ]]
rmdir "$FIXTURE/prefix"
if [[ $backend == linux && ${FIXTURE_MACOS_LOCK:-} == 1 ]]; then
  touch "$FIXTURE/lock-tool-error"
  reject apply 'Cannot acquire the shared Homebrew apply lock (exit 73)' 'Repair lockf or system Perl'
  rm "$FIXTURE/lock-tool-error"
fi

FIXTURE_SUDO_LISTING='' reject apply 'Cannot verify sudo privileges for testbrew'
[[ -f $FIXTURE/account && -d $FIXTURE/owner && ! -e $FIXTURE/owner-taken && ! -e $published ]]
touch "$FIXTURE/owner/conflict"
reject apply 'Root-owned home' 'is not empty'
[[ -f $FIXTURE/owner/conflict && ! -e $FIXTURE/owner-taken ]]
rm "$FIXTURE/owner/conflict"
mkdir "$FIXTURE/prefix"
ln -s "$FIXTURE/global/bin" "$FIXTURE/prefix/bin"
reject apply "$FIXTURE/prefix/bin points outside $FIXTURE/prefix to $FIXTURE/global/bin" \
  'Resolve the link before retrying.'
[[ $(readlink "$FIXTURE/prefix/bin") == "$FIXTURE/global/bin" && ! -e $published ]]
[[ $("$FIXTURE/global/bin/neighbor") == neighbor ]]
rm "$FIXTURE/prefix/bin"
FIXTURE_SUDO_LISTING='Matching Defaults entries for testbrew on buildhost:
    env_reset

User testbrew may run the following commands on buildhost:
    (root) /usr/bin/id' reject apply 'testbrew has sudo privileges'
FIXTURE_SUDO_STATUS=1 FIXTURE_SUDO_LISTING='sudo: unable to initialize policy plugin' \
  reject apply 'Cannot verify sudo privileges for testbrew' 'unable to initialize policy plugin'
FIXTURE_SUDO_LISTING='User another-user is not allowed to run sudo on buildhost.' \
  reject apply 'Cannot verify sudo privileges for testbrew'
[[ ! -e $published ]]
if [[ $backend == linux ]]; then
  touch "$bootstrap/old-git"
  reject apply "Git at $bootstrap/git reports git version 2.22.0." \
    "Install Git 2.30.0 or newer in $bootstrap" \
    "\"$micromamba\" create"
  [[ ! -e $published ]]
  rm "$bootstrap/old-git"
  tools="${bootstrap%/*}/tools"
  mkdir -p "$tools/include"
  touch "$tools/include/cursesf.h"
  chmod 0664 "$tools/include/cursesf.h"
  reject plan "Ownership or permission conflict at $tools/include/cursesf.h"
  reject apply "Ownership or permission conflict at $tools/include/cursesf.h"
  chmod -R go-w "$tools"
  run plan
  mv "${bootstrap%/*}" "$FIXTURE/bootstrap-removed"
  touch "$FIXTURE/system/bin/old-curl"
  reject plan "curl at $FIXTURE/system/bin/curl reports 7.29.0." \
    "Install curl 7.41.0 or newer in $bootstrap" \
    "\"$micromamba\" create"
  rm "$FIXTURE/system/bin/old-curl"
  run plan
  [[ ! -e $published && ! -e ${bootstrap%/*} ]]
fi

chmod u-w "$FIXTURE/prefix"
reject apply "$FIXTURE/prefix is unwritable by testbrew. Restore owner write permission and retry apply."
[[ ! -e $published && ! -e $FIXTURE/owner/installations ]]
chmod u+w "$FIXTURE/prefix"
touch "$FIXTURE/fail-bootstrap"
FIXTURE_RESTRICTIVE_UMASK=1 reject apply 'installer failed'
[[ -x $FIXTURE/prefix/bin/brew && -d $published && ! -e $published/env.sh ]]
[[ $(find "$published" -maxdepth 0 -perm 0755 -print) == "$published" ]]
[[ $(find "$FIXTURE/prefix/etc" -maxdepth 0 -perm 0755 -print) == "$FIXTURE/prefix/etc" ]]
grep -F 'with sudo disabled. Fix the installer error and retry apply.' "$FIXTURE/stderr" >/dev/null
rm "$FIXTURE/fail-bootstrap"
if [[ $backend == linux ]]; then
  touch "$FIXTURE/owner/fail-bundle-curl"
  reject apply 'Homebrew Bundle failed (exit 19). Resolve the error and retry apply.'
  [[ -f $published/.bootstrap-complete && ! -e $published/.bootstrap-tools-ready &&
    ! -e $published/env.sh ]]
  [[ -x $FIXTURE/prefix/opt/git/bin/git && -x $FIXTURE/prefix/opt/curl/bin/curl ]]
  rm "$FIXTURE/owner/fail-bundle-curl"
  for tool in git curl; do
    touch "$FIXTURE/owner/fail-brewed-$tool-https"
    reject apply "$FIXTURE/prefix/opt/$tool/bin/$tool failed to reach" \
      'Fix HTTPS access and retry apply.' "Fixture $tool HTTPS failure"
    [[ -f $published/.bootstrap-complete && ! -e $published/.bootstrap-tools-ready &&
      ! -e $published/env.sh && ! -e $published/Brewfile &&
      ! -e ${bootstrap%/*} ]]
    [[ -z $(find "$published" -name '.apply.*' -print) ]]
    rm "$FIXTURE/owner/fail-brewed-$tool-https"
  done
  mv "$FIXTURE/bootstrap-removed" "${bootstrap%/*}"
  touch "$FIXTURE/system/bin/old-git" "$FIXTURE/system/bin/old-curl"
fi
rm "$FIXTURE/compiler-preflight"
run apply
[[ -f $FIXTURE/compiler-preflight ]]
rm "$FIXTURE/compiler-preflight"
[[ $(wc -l <"$FIXTURE/owner/installations") -eq 2 ]]
if [[ $backend == linux ]]; then
  grep -F 'bootstrap bundle install --no-upgrade' "$FIXTURE/owner/brew-operations" >/dev/null
  grep -F 'system bundle check --no-upgrade' "$FIXTURE/owner/brew-operations" >/dev/null
  [[ -f $published/.bootstrap-tools-ready ]]
  mv "${bootstrap%/*}" "$FIXTURE/bootstrap-removed"
  touch "$FIXTURE/owner/fail-brewed-git-https" "$FIXTURE/owner/fail-brewed-curl-https"
  run plan
  grep -Fx 'git version 2.45.0' "$log" >/dev/null
  grep -Fx 'curl 8.9.0' "$log" >/dev/null
  [[ ! -e $FIXTURE/compiler-preflight ]]
  rm "$FIXTURE/system/bin/old-git" "$FIXTURE/system/bin/old-curl"
fi
FIXTURE_SUDO_STATUS=1 run check
if [[ $backend == linux ]]; then
  grep -Fx 'as: binutils 1' "$log" >/dev/null
  grep -Fx 'ld: binutils 1' "$log" >/dev/null
fi
cmp "$repo/Brewfile" "$published/Brewfile"
cmp "$repo/env.sh" "$published/env.sh"
[[ $("$FIXTURE/prefix/opt/cmake/bin/cmake") == 'cmake 1' ]]
[[ -x $FIXTURE/prefix/opt/gcc/bin/gcc-15 && -x $FIXTURE/prefix/opt/llvm/bin/clangd ]]
[[ -z $(ls -A "$FIXTURE/etc") && ! -e $published/tools ]]
[[ ! -e $FIXTURE/global/bin/brew && ! -L $FIXTURE/global/bin/brew ]]
reject_global_brew
ln -s "$FIXTURE/global/bin" "$FIXTURE/prefix/sbin"
reject apply "$FIXTURE/prefix/sbin points outside $FIXTURE/prefix to $FIXTURE/global/bin" \
  'Resolve the link before retrying.'
[[ $(readlink "$FIXTURE/prefix/sbin") == "$FIXTURE/global/bin" ]]
[[ $("$FIXTURE/global/bin/neighbor") == neighbor ]]
rm "$FIXTURE/prefix/sbin"
mkdir -p "$FIXTURE/prefix/share"
ln -s "$FIXTURE/global/bin" "$FIXTURE/prefix/share/lua"
reject apply "$FIXTURE/prefix/share/lua points outside $FIXTURE/prefix to $FIXTURE/global/bin" \
  'Resolve the link before retrying.'
[[ $(readlink "$FIXTURE/prefix/share/lua") == "$FIXTURE/global/bin" ]]
[[ $("$FIXTURE/global/bin/neighbor") == neighbor ]]
rm "$FIXTURE/prefix/share/lua"
ln "$published/Brewfile" "$FIXTURE/original-Brewfile"
ln "$published/env.sh" "$FIXTURE/original-env.sh"
run apply
grep -Fx None "$log" >/dev/null
[[ ! -e $FIXTURE/compiler-preflight ]]
[[ $published/Brewfile -ef $FIXTURE/original-Brewfile ]]
[[ $published/env.sh -ef $FIXTURE/original-env.sh ]]
if [[ $backend == linux ]]; then
  [[ $(grep -Fxc 'git version 2.45.0' "$log") == 1 && $(grep -Fxc 'curl 8.9.0' "$log") == 1 ]]
fi

printf '\n# Updated helper\n' >>"$repo/env.sh"
touch "$FIXTURE/pause-publish"
"$test_bash" "$repo/manage.sh" apply >"$FIXTURE/holding-apply" 2>&1 &
holding_pid=$!
for ((attempt = 0; attempt < 100; attempt++)); do
  [[ -e $FIXTURE/publish-ready ]] && break
  kill -0 "$holding_pid" 2>/dev/null || break
  sleep 0.1
done
[[ -e $FIXTURE/publish-ready ]] || {
  cat "$FIXTURE/holding-apply" >&2
  exit 1
}
reject apply 'Another shared Homebrew apply' 'Wait for it to finish and retry.'
reject uninstall 'Another shared Homebrew apply' <<<"$FIXTURE/prefix"
if [[ $backend == linux && ${FIXTURE_MACOS_LOCK:-} == 1 ]]; then
  touch "$FIXTURE/no-lockf"
  reject apply 'Another shared Homebrew apply' 'Wait for it to finish and retry.'
  rm "$FIXTURE/no-lockf"
fi
kill -TERM "$holding_pid"
status=0
wait "$holding_pid" || status=$?
[[ $status -eq 143 ]] || {
  cat "$FIXTURE/holding-apply" >&2
  exit 1
}
[[ -z $(find "$published" -name '.apply.*' -print) ]]
[[ $published/env.sh -ef $FIXTURE/original-env.sh ]]

printf 'brew "ninja"\n' >>"$repo/Brewfile"
touch "$FIXTURE/owner/fail-bundle"
reject apply 'Homebrew Bundle failed' 'Resolve the error and retry apply.'
grep -Fx -- '-fixture-lib 1' "$log" >/dev/null
grep -Fx -- '+fixture-lib 2' "$log" >/dev/null
[[ $(cat "$published/Brewfile") == "$(write_brewfile cmake)" ]]
[[ -z $(find "$published" -name '.apply.*' -print) ]]
rm "$FIXTURE/owner/fail-bundle"
run apply
[[ ! -e $FIXTURE/compiler-preflight ]]
if [[ $backend == linux ]]; then
  rm "$FIXTURE/owner/fail-brewed-git-https" "$FIXTURE/owner/fail-brewed-curl-https"
fi
run check

chmod o+w "$FIXTURE/prefix/Cellar/ninja/1/bin/ninja"
reject check 'permission' 'Review owner and write access and retry.'
chmod o-w "$FIXTURE/prefix/Cellar/ninja/1/bin/ninja"
mkdir -p "$FIXTURE/external/bin"
cp "$FIXTURE/prefix/opt/ninja/bin/ninja" "$FIXTURE/external/bin/"
mv "$FIXTURE/prefix/opt/ninja" "$FIXTURE/prefix/opt/saved"
ln -s "$FIXTURE/external" "$FIXTURE/prefix/opt/ninja"
reject check 'escapes' 'Repair the link and retry.'
rm "$FIXTURE/prefix/opt/ninja"
mv "$FIXTURE/prefix/opt/saved" "$FIXTURE/prefix/opt/ninja"
if [[ $backend == macos ]]; then
  chmod +a 'everyone allow add_file,delete_child' "$published"
  reject check 'ACL' 'Correct the entries listed above and retry.'
  chmod -N "$published"
fi

# Exercise the Linux parser's effective and inheritable ACLs, also on macOS without getfacl.
(
  # shellcheck source=/dev/null
  source "$tests/../manage.sh"
  # shellcheck source=/dev/null
  source "$tests/../linux.sh"
  # platform_acl calls the host's getfacl.
  # shellcheck disable=SC2329
  getfacl() { printf '%s\n' "$acl"; }
  acl=$'user:500:rw-\t#effective:r--'
  platform_acl "$published/env.sh" no 0 '' r
  for acl in 'user:500:rw-' 'default:group::rw-' $'user:500:r--\t#effective:---'; do
    if (platform_acl "$published/env.sh" no 0 '' r) >"$log" 2>&1; then
      echo "Unexpectedly accepted ACL $acl" >&2
      exit 1
    fi
    grep -F 'Conflicting ACL' "$log" >/dev/null
    grep -F 'Correct those entries and retry.' "$log" >/dev/null
  done
)

write_brewfile ninja extra-tool >"$repo/Brewfile"
reject check 'Published Brewfile differs' 'Run apply to update it.'
ln "$published/env.sh" "$FIXTURE/updated-env.sh"
run apply
[[ $published/env.sh -ef $FIXTURE/updated-env.sh ]]
[[ -x $FIXTURE/prefix/opt/cmake/bin/cmake ]]
cmp "$repo/Brewfile" "$published/Brewfile"
run check
# Run maintenance through the published helper and a simulated sudo.
cp "$published/Brewfile" "$published/upgrade Brewfile"
(
  # shellcheck disable=SC2329
  sudo() {
    [[ $1 == -u && $2 == testbrew ]] || return 2
    shift 2
    "$@"
  }
  # shellcheck source=/dev/null
  source "$published/env.sh"
  owner_brew update
  owner_brew bundle upgrade --file="$published/upgrade Brewfile"
  status=0
  owner_brew fixture-unsupported-command || status=$?
  [[ $status -eq 2 ]]
) >"$log"
grep -Fx 'system update' "$FIXTURE/owner/brew-operations" >/dev/null
grep -Fx "system bundle upgrade --file=$published/upgrade Brewfile" \
  "$FIXTURE/owner/brew-operations" >/dev/null
rm "$published/upgrade Brewfile"
if [[ $backend == linux ]]; then
  [[ -f $published/.bootstrap-tools-ready ]]
  [[ ! -e ${bootstrap%/*} ]]
  touch "$FIXTURE/owner/broken-curl"
  reject check "curl at $FIXTURE/prefix/opt/curl/bin/curl cannot run as testbrew."
  grep -F 'Repair that executable and retry apply.' "$FIXTURE/stderr" >/dev/null
  rm "$FIXTURE/owner/broken-curl"
  : >"$FIXTURE/owner/brew-operations"
  run apply
  run check
  if grep -Evq '^system ' "$FIXTURE/owner/brew-operations"; then
    cat "$FIXTURE/owner/brew-operations" >&2
    exit 1
  fi
  grep -F 'system bundle install --no-upgrade' "$FIXTURE/owner/brew-operations" >/dev/null
  grep -F 'system bundle check --no-upgrade' "$FIXTURE/owner/brew-operations" >/dev/null
  # shellcheck disable=SC2016
  /usr/bin/env -i HOME="$FIXTURE/developer" PATH=/usr/bin:/bin FIXTURE="$FIXTURE" \
    "$test_bash" -ec '
      source "$FIXTURE/prefix/etc/homebrew-shared/env.sh"
      homebrew-shared-path-prepend
      [[ $(command -v brew) == "$FIXTURE/prefix/bin/brew" ]]
      [[ :$PATH: != *:"$FIXTURE/prefix/opt/git/bin":* ]]
      [[ :$PATH: != *:"$FIXTURE/prefix/opt/curl/bin":* ]]
      homebrew-shared-path-remove
      homebrew-shared-tool-path-prepend git curl llvm lld binutils
      [[ $(command -v git) == "$FIXTURE/prefix/opt/git/bin/git" ]]
      [[ $(command -v curl) == "$FIXTURE/prefix/opt/curl/bin/curl" ]]
      [[ $(command -v clangd) == "$FIXTURE/prefix/opt/llvm/bin/clangd" ]]
      [[ $(command -v ld.lld) == "$FIXTURE/prefix/opt/lld/bin/ld.lld" ]]
      [[ $(command -v ld) == "$FIXTURE/prefix/opt/binutils/bin/ld" ]]
      [[ $(git --version) == "git version 2.45.0" && $(curl --version) == "curl 8.9.0" ]]
      homebrew-shared-path-remove
      homebrew-shared-toolchain gcc
      [[ $CC == "$FIXTURE/prefix/opt/gcc/bin/gcc-15" ]]
      [[ $CXX == "$FIXTURE/prefix/opt/gcc/bin/g++-15" ]]
      [[ $(command -v as) == "$FIXTURE/prefix/opt/binutils/bin/as" ]]
      [[ $(homebrew-shared-run llvm -- /usr/bin/printenv CC) == "$FIXTURE/prefix/opt/llvm/bin/clang" ]]
      [[ $CC == "$FIXTURE/prefix/opt/gcc/bin/gcc-15" ]]
    '
  # The adoption scenario below models a host migrating from bootstrap.
  mv "$FIXTURE/bootstrap-removed" "${bootstrap%/*}"
fi
[[ $("$FIXTURE/prefix/opt/extra-tool/bin/extra-tool") == 'extra-tool 1' ]]
mv "$published" "$FIXTURE/old-publication"
touch "$FIXTURE/fail-bootstrap" "$FIXTURE/interrupt-stage"
status=0
"$test_bash" "$repo/manage.sh" apply >"$log" 2>&1 || status=$?
[[ $status -eq 143 ]]
grep -F 'Using the existing Homebrew' "$log" >/dev/null
[[ -f $published/.bootstrap-complete && ! -e $published/env.sh ]]
[[ -z $(find "$published" -name '.apply.*' -print) ]]
rm "$FIXTURE/interrupt-stage"
run apply
[[ $(wc -l <"$FIXTURE/owner/installations") -eq 2 ]]
run check
mv "$repo" "$FIXTURE/checkout-offline"
[[ $("$FIXTURE/prefix/opt/ninja/bin/ninja") == 'ninja 1' ]]
[[ -z $(ls -A "$FIXTURE/etc") && ! -e $published/tools ]]
mv "$FIXTURE/checkout-offline" "$repo"

# Only the managed prefix may be removed, even after adopting an existing Brew.
prefix="$FIXTURE/prefix"
reject uninstall 'cancelled' </dev/null
reject uninstall 'cancelled' <<<"$FIXTURE"
grep -F "$prefix" "$log" >/dev/null
mv "$published/.bootstrap-complete" "$FIXTURE/marker"
reject uninstall '.bootstrap-complete' <<<"$prefix"
ln -s "$FIXTURE/marker" "$published/.bootstrap-complete"
reject uninstall '.bootstrap-complete' <<<"$prefix"
rm "$published/.bootstrap-complete"
mv "$FIXTURE/marker" "$published/.bootstrap-complete"
mv "$prefix" "$FIXTURE/real-prefix"
ln -s "$FIXTURE/real-prefix" "$prefix"
reject uninstall 'not a real directory' <<<"$prefix"
rm "$prefix"
mv "$FIXTURE/real-prefix" "$prefix"
touch "$FIXTURE/wrong-owner"
reject uninstall 'Ownership conflict' <<<"$prefix"
rm "$FIXTURE/wrong-owner"
touch "$FIXTURE/mounted"
reject uninstall 'mount' <<<"$prefix"
rm "$FIXTURE/mounted"
run check

# No Brew executable is needed. Leave other data and external link targets alone.
rm "$prefix/bin/brew"
mkdir -p "$FIXTURE/owner/.cache/Homebrew"
touch "$FIXTURE/owner/.cache/Homebrew/keep" "$prefix/.local-data"
ln -s "$FIXTURE/external" "$prefix/linked-directory"
touch "$FIXTURE/skip-delete"
reject uninstall 'incomplete' 'retry uninstall' <<<"$prefix"
[[ -f $published/.bootstrap-complete && -f $prefix/.local-data ]]
rm "$FIXTURE/skip-delete"
touch "$FIXTURE/interrupt-uninstall"
status=0
"$test_bash" "$repo/manage.sh" uninstall <<<"$prefix" >"$log" 2>&1 || status=$?
[[ $status -eq 143 && -f $published/.bootstrap-complete && ! -e $published/env.sh ]]
rm "$FIXTURE/interrupt-uninstall"
run uninstall <<<"$prefix"
[[ ! -e $prefix && ! -L $prefix && -f $FIXTURE/owner/.cache/Homebrew/keep ]]
[[ -f $FIXTURE/account && -x $FIXTURE/external/bin/ninja && -x $bootstrap/curl ]]
[[ -x $FIXTURE/global/bin/neighbor && -f $repo/Brewfile && -f $repo/env.sh ]]
rm "$FIXTURE/fail-bootstrap"
run apply
[[ $(wc -l <"$FIXTURE/owner/installations") -eq 3 && ! -e $prefix/.local-data ]]
run check

if [[ $backend == linux && ${FIXTURE_MACOS_LOCK:-} == 1 ]]; then
  printf 'Provisioning fixture passed with the macOS lockf contract on Linux\n'
else
  printf 'Provisioning fixture passed on %s\n' "$(uname -s)"
  if [[ $backend == linux ]]; then
    FIXTURE_MACOS_LOCK=1 "$test_bash" "$0"
  fi
fi
