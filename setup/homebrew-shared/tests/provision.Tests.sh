#!/bin/bash
set -euo pipefail

tests=$(cd -- "$(dirname -- "$0")" && pwd -P)
FIXTURE=$(mktemp -d "${TMPDIR:-/tmp}/shared-brew.XXXXXXXX")
export FIXTURE PRIVATE_SENTINEL=must_be_removed
trap 'rm -rf -- "$FIXTURE"' EXIT
repo="$FIXTURE/private checkout"
published="$FIXTURE/etc/homebrew-shared"
log="$FIXTURE/result"
mkdir -p "$repo" "$FIXTURE/etc" "$FIXTURE/bootstrap"
chmod 0700 "$repo"
cp "$tests"/../{manage.sh,linux.sh,macos.sh,env.sh} "$repo/"
# Admit this unprivileged process to the temporary copy's apply and check operations.
sed 's/((EUID == 0))/true/g' "$tests/../manage.sh" >"$repo/manage.sh"
case $(uname -s) in
  Darwin) backend=macos ;;
  Linux) backend=linux ;;
  *)
    echo 'Requires Linux or macOS' >&2
    exit 1
    ;;
esac
cat "$tests/fixtures/platform.sh" >>"$repo/$backend.sh"
printf 'brew "cmake"\n' >"$repo/Brewfile"
cp "$tests/fixtures/brew.sh" "$FIXTURE/bootstrap/brew"
chmod +x "$FIXTURE/bootstrap/brew"
cat >"$FIXTURE/bootstrap/curl" <<'STUB'
#!/bin/bash
# Return the installer contents to the administrator staging the script.
cat <<'INSTALLER'
set -eu
root=${HOME%/*}
[[ -d $root/etc/homebrew-shared && $PWD == /usr ]]
[[ $NONINTERACTIVE == 1 && $HOMEBREW_NO_SUDO == 1 ]]
echo bootstrap >>"$HOME/installations"
mkdir -p "$root/prefix/bin"
cp "$root/bootstrap/brew" "$root/prefix/bin/brew"
[[ ! -e $root/fail-bootstrap ]]
INSTALLER
STUB
chmod +x "$FIXTURE/bootstrap/curl"

run() { /bin/bash "$repo/manage.sh" "$@" >"$log" 2>&1 || {
  cat "$log" >&2
  return 1
}; }
reject() {
  if /bin/bash "$repo/manage.sh" "$1" >"$log" 2>&1; then
    echo "Expected $1 to fail" >&2
    exit 1
  fi
  grep -F -- "$2" "$log" >/dev/null || {
    cat "$log" >&2
    exit 1
  }
}

run plan
[[ -z $(ls -A "$FIXTURE/etc") && ! -e $FIXTURE/prefix && ! -e $FIXTURE/account ]]
mkdir "$FIXTURE/prefix"
reject apply 'has no dedicated account'
[[ ! -e $published && ! -e $FIXTURE/account ]]
rmdir "$FIXTURE/prefix"

touch "$FIXTURE/fail-bootstrap"
reject apply 'installer failed'
[[ -x $FIXTURE/prefix/bin/brew && -d $published && ! -e $published/env.sh ]]
# The personal installer must respect the first-install marker even if brew already exists.
personal="$FIXTURE/personal checkout"
mkdir -p "$personal/setup" "$personal/brew/.config/homebrew" "$FIXTURE/personal/bin"
cp "$repo/Brewfile" "$personal/brew/.config/homebrew/Brewfile"
sed -e "s|/etc/homebrew-shared|$published|g" -e "s|/opt/homebrew|$FIXTURE/prefix|g" \
  -e "s|/home/linuxbrew/\.linuxbrew|$FIXTURE/prefix|g" -e 's/((EUID != 0))/true/' \
  "$tests/../../homebrew.sh" >"$personal/setup/homebrew.sh"
if HOME="$FIXTURE/personal" PATH="$FIXTURE/prefix/bin:$PATH" \
  HOMEBREW_PREFIX="$FIXTURE/prefix" HOMEBREW_BREW_FILE='' \
  /bin/bash "$personal/setup/homebrew.sh" --dry-run >"$log" 2>&1; then
  echo 'Personal installer accepted an incomplete shared installation' >&2
  exit 1
fi
grep -F 'managed by the administrator' "$log" >/dev/null
cp "$FIXTURE/bootstrap/brew" "$FIXTURE/personal/bin/brew"
HOME="$FIXTURE/personal" HOMEBREW_BREW_FILE="$FIXTURE/personal/bin/brew" \
  /bin/bash "$personal/setup/homebrew.sh" --dry-run >"$log" 2>&1
grep -F "Using Homebrew: $FIXTURE/personal/bin/brew" "$log" >/dev/null
HOME="$FIXTURE/personal" HOMEBREW_BREW_FILE='' HOMEBREW_PREFIX="$FIXTURE/personal" /bin/bash \
  "$personal/setup/homebrew.sh" --dry-run >"$log" 2>&1
grep -F "Using Homebrew: $FIXTURE/personal/bin/brew" "$log" >/dev/null

rm "$FIXTURE/fail-bootstrap"
run apply
[[ $(wc -l <"$FIXTURE/owner/installations") -eq 2 ]]
run check
cmp "$repo/Brewfile" "$published/Brewfile"
cmp "$repo/env.sh" "$published/env.sh"
[[ $("$published/tools/cmake/cmake") == 'cmake 1' ]]
run apply
grep -Fx None "$log" >/dev/null
(
  # shellcheck source=/dev/null
  source "$tests/../$backend.sh"
  exec 9>>"$FIXTURE/etc/.homebrew-shared.lock"
  platform_lock
  reject apply 'Another shared Homebrew apply'
)

printf 'brew "ninja"\n' >>"$repo/Brewfile"
touch "$FIXTURE/owner/fail-bundle"
reject apply 'Homebrew Bundle failed'
grep -Fx -- '-fixture-lib 1' "$log" >/dev/null
grep -Fx -- '+fixture-lib 2' "$log" >/dev/null
[[ ! -e $published/tools/ninja && $(cat "$published/Brewfile") == 'brew "cmake"' ]]
rm "$FIXTURE/owner/fail-bundle"
run apply
run check

chmod o+w "$FIXTURE/prefix/Cellar/ninja/1/bin/ninja"
reject check 'permission'
chmod o-w "$FIXTURE/prefix/Cellar/ninja/1/bin/ninja"
mkdir -p "$FIXTURE/external/bin"
cp "$FIXTURE/prefix/opt/ninja/bin/ninja" "$FIXTURE/external/bin/"
mv "$FIXTURE/prefix/opt/ninja" "$FIXTURE/prefix/opt/saved"
ln -s "$FIXTURE/external" "$FIXTURE/prefix/opt/ninja"
reject check 'escapes'
rm "$FIXTURE/prefix/opt/ninja"
mv "$FIXTURE/prefix/opt/saved" "$FIXTURE/prefix/opt/ninja"
if [[ $backend == macos ]]; then
  chmod +a 'everyone allow add_file,delete_child' "$published/tools"
  reject check 'ACL'
  chmod -N "$published/tools"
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
  done
)

printf 'brew "ninja"\nbrew "extra-tool"\n' >"$repo/Brewfile"
reject check 'Published Brewfile differs'
run apply
[[ -x $FIXTURE/prefix/opt/cmake/bin/cmake && ! -e $published/tools/cmake ]]
run check
[[ $("$published/tools/extra-tool/extra-tool") == 'extra-tool 1' ]]
mv "$published" "$FIXTURE/old-publication"
touch "$FIXTURE/fail-bootstrap"
run apply
grep -F 'Using the existing Homebrew' "$log" >/dev/null
[[ $(wc -l <"$FIXTURE/owner/installations") -eq 2 ]]
run check
mv "$repo" "$FIXTURE/checkout-offline"
[[ $("$published/tools/ninja/ninja") == 'ninja 1' ]]
printf 'Provisioning fixture passed on %s\n' "$(uname -s)"
