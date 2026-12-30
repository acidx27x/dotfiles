#!/usr/bin/env bash
# Exercise personal setup with fixture Brews and the real Stow entrypoint.
set -euo pipefail

setup=$(cd -- "${BASH_SOURCE[0]%/*}/.." && pwd -P)
fixture=$(mktemp -d "${TMPDIR:-/tmp}/personal brew.XXXXXXXX")
trap 'rm -rf -- "$fixture"' EXIT
fixture=$(cd -- "$fixture" && pwd -P)
repo="$fixture/checkout"
target="$fixture/home"
standard="$fixture/standard"
personal="$fixture/personal"
marker="$standard/etc/homebrew-shared"
tools="$fixture/tools"
calls="$fixture/calls"
stderr="$fixture/stderr"
mkdir -p "$repo/setup/homebrew-shared" "$tools" \
  "$standard/bin" "$personal/bin" "$target"
cp -R "$setup/../brew" "$setup/../stow" "$repo/"
cp "$setup/homebrew-shared/paths.sh" "$repo/setup/homebrew-shared/"
cp "$setup/stow.sh" "$repo/setup/"
# shellcheck disable=SC2016 # Expand the fixture variables when the copied setup runs.
sed -e 's|/home/linuxbrew/\.linuxbrew|"$TEST_STANDARD"|g' -e 's|/opt/homebrew|"$TEST_STANDARD"|g' \
  -e 's/((EUID != 0))/true/' \
  "$setup/homebrew.sh" >"$repo/setup/homebrew.sh"
stow=$(type -P stow)
ln -s "$(type -P perl)" "$tools/perl"
cat >"$fixture/brew" <<'STUB'
#!/bin/bash
set -eu
prefix=${0%/bin/brew}
printf '%s\t%s\n' "$0" "$*" >>"$TEST_CALLS"
case $1 in
  --prefix)
    if [[ -n ${FAIL_PREFIX:-} ]]; then echo 'fixture prefix error' >&2; exit 19; fi
    echo "${REPORT_PREFIX:-$prefix}"
    ;;
  install)
    [[ "$*" == 'install stow' ]]
    [[ -z ${FAIL_INSTALL:-} ]] || exit 23
    [[ -n ${SKIP_STOW:-} ]] || ln -s "$TEST_STOW" "$prefix/bin/stow"
    ;;
  bundle)
    [[ "$*" == 'bundle --global --no-upgrade' && -L $XDG_CONFIG_HOME/homebrew/Brewfile ]]
    [[ -z ${FAIL_BUNDLE:-} ]] || exit 27
    ;;
  *) exit 99 ;;
esac
STUB
chmod +x "$fixture/brew"
cp "$fixture/brew" "$standard/bin/brew"
cp "$fixture/brew" "$personal/bin/brew"
ln -s "$standard/bin/brew" "$personal/bin/linked"
ln -s "$standard" "$fixture/prefix-alias"
cat >"$personal/bin/wrapped" <<'STUB'
#!/bin/bash
exec "$TEST_STANDARD/bin/brew" "$@"
STUB
chmod +x "$personal/bin/wrapped"

run() {
  env -i HOME="$target" PATH="$tools:/usr/bin:/bin" TMPDIR="$fixture" \
    TEST_STANDARD="$standard" \
    TEST_CALLS="$calls" TEST_STOW="$stow" TEST_BREW_TEMPLATE="$fixture/saved-brew" \
    "$@" >"$fixture/stdout" 2>"$stderr"
}
reject() {
  local expected=$1 cause=$2 recovery=$3 status=0
  shift 3
  run "$@" || status=$?
  if [[ $status != "$expected" ]] || ! grep -Fq -- "$cause" "$stderr" ||
    ! grep -Fq -- "$recovery" "$stderr" || [[ $(grep -c '^\[ERROR\]' "$stderr") != 1 ]]; then
    cat "$stderr" >&2
    printf 'Expected status %s, cause "%s" and recovery "%s"; got %s\n' \
      "$expected" "$cause" "$recovery" "$status" >&2
    exit 1
  fi
}
entry=("$BASH" "$repo/setup/homebrew.sh")
run "${entry[@]}" --dry-run
grep -Fq "Using Homebrew: $standard/bin/brew" "$stderr"
[[ ! -e $target/.config ]]
reject 1 'Unknown argument' '--help' "${entry[@]}" --bad
run "${entry[@]}" --help
reject 1 'HOME must be absolute' 'Set HOME' HOME=relative "${entry[@]}"
reject 1 'Required command not found: uname' 'Install it' PATH="$tools" "${entry[@]}"
mv "$repo/brew/.config/homebrew/Brewfile" "$fixture/Brewfile"
reject 1 'Cannot read' 'Restore the repository Brewfile' "${entry[@]}"
mv "$fixture/Brewfile" "$repo/brew/.config/homebrew/Brewfile"
cat >"$tools/uname" <<'STUB'
#!/bin/sh
case "$1" in
  -s) echo "${TEST_PLATFORM:-Darwin}" ;;
  -m) echo "$TEST_ARCH" ;;
esac
STUB
chmod +x "$tools/uname"
reject 1 'Unsupported platform: unsupported' 'Linux or native Apple Silicon macOS' \
  TEST_PLATFORM=unsupported "${entry[@]}"
: >"$calls"
reject 1 'current architecture: x86_64' 'native arm64 shell' TEST_ARCH=x86_64 "${entry[@]}"
[[ ! -s $calls && ! -e $target/.config ]]
run TEST_ARCH=arm64 "${entry[@]}" --dry-run
grep -Fq "Using Homebrew: $standard/bin/brew" "$stderr"
mv "$tools/uname" "$fixture/uname"

for phase in incomplete published; do
  mkdir -p "$marker"
  if [[ $phase == published ]]; then touch "$marker/env.sh"; fi
  : >"$calls"
  reject 1 'reserved for shared' 'Set HOMEBREW_BREW_FILE' \
    PATH="$personal/bin:$tools:/usr/bin:/bin" "${entry[@]}"
  reject 1 "$standard/bin/brew" 'Set HOMEBREW_BREW_FILE' \
    HOMEBREW_PREFIX="$standard" "${entry[@]}"
  reject 1 "resolves to $standard/bin/brew" 'Set HOMEBREW_BREW_FILE' \
    HOMEBREW_BREW_FILE="$personal/bin/linked" "${entry[@]}"
  reject 1 "resolves to $standard/bin/brew" 'Set HOMEBREW_BREW_FILE' \
    HOMEBREW_PREFIX="$fixture/prefix-alias" "${entry[@]}"
  reject 1 'No executable' 'Set HOMEBREW_BREW_FILE' \
    HOMEBREW_BREW_FILE="$personal/missing" "${entry[@]}"
  for mode in full selected; do
    reject 1 'Shared Homebrew is active' 'homebrew-shared-path-remove' \
      HOMEBREW_SHARED_MODE="$mode" HOMEBREW_PREFIX="$personal" "${entry[@]}"
  done
  [[ ! -s $calls ]]
  reject 1 "invalid prefix 'relative'" 'Set HOMEBREW_BREW_FILE' \
    REPORT_PREFIX=relative HOMEBREW_BREW_FILE="$personal/bin/brew" "${entry[@]}"
  : >"$calls"
  reject 1 "$personal/bin/wrapped reports $standard" 'Set HOMEBREW_BREW_FILE' \
    HOMEBREW_BREW_FILE="$personal/bin/wrapped" "${entry[@]}"
  [[ $(cat "$calls") == "$standard/bin/brew"$'\t--prefix' && ! -e $target/.config ]]
  reject 1 "$personal/bin/brew reports /${standard}" 'Set HOMEBREW_BREW_FILE' \
    REPORT_PREFIX="/$standard" HOMEBREW_BREW_FILE="$personal/bin/brew" "${entry[@]}"
  reject 19 'fixture prefix error' 'Set HOMEBREW_BREW_FILE' \
    FAIL_PREFIX=1 HOMEBREW_PREFIX="$personal" "${entry[@]}"
  run HOMEBREW_BREW_FILE="$personal/bin/brew" "${entry[@]}" --dry-run
  grep -Fq "Using Homebrew: $personal/bin/brew" "$stderr"
done

reject 1 'system directories' 'separate personal Homebrew prefix' \
  REPORT_PREFIX=/usr/bin HOMEBREW_BREW_FILE="$personal/bin/brew" "${entry[@]}"
mkdir "$fixture/global-bin"
printf 'unrelated executable\n' >"$fixture/global-bin/neighbor"
chmod +x "$fixture/global-bin/neighbor"
ln -s "$fixture/global-bin" "$personal/sbin"
: >"$calls"
reject 1 "$personal/sbin points outside" 'Resolve the link' \
  HOMEBREW_PREFIX="$personal" "${entry[@]}"
[[ $(cat "$calls") == "$personal/bin/brew"$'\t--prefix' && ! -e $target/.config ]]
unlink "$personal/sbin"

reject 23 'Stow installation failed' 'retry' \
  FAIL_INSTALL=1 HOMEBREW_PREFIX="$personal" "${entry[@]}"
reject 1 "$personal/bin/stow" 'reinstall stow' SKIP_STOW=1 HOMEBREW_PREFIX="$personal" "${entry[@]}"
mkdir -p "$target/.config/homebrew"
echo 'local file' >"$target/.config/homebrew/Brewfile"
reject 1 'Stow preflight failed' 'Resolve the Stow error' HOMEBREW_PREFIX="$personal" "${entry[@]}"
[[ $(cat "$target/.config/homebrew/Brewfile") == 'local file' ]]
mv "$target/.config/homebrew/Brewfile" "$target/Brewfile.backup"
reject 27 'Homebrew Bundle failed' 'rerun setup/homebrew.sh' \
  FAIL_BUNDLE=1 HOMEBREW_PREFIX="$personal" "${entry[@]}"
run HOMEBREW_PREFIX="$personal" "${entry[@]}"
[[ -L $target/.config/homebrew/Brewfile &&
  $target/.config/homebrew/Brewfile -ef $repo/brew/.config/homebrew/Brewfile ]]
: >"$calls"
reject 1 'managed' 'Set HOMEBREW_BREW_FILE' HOMEBREW_BREW_FILE="$personal/bin/wrapped" "${entry[@]}"
[[ $(cat "$calls") == "$standard/bin/brew"$'\t--prefix' ]]
run HOMEBREW_BREW_FILE="$personal/bin/brew" "${entry[@]}"
grep -Fq 'bundle --global --no-upgrade' "$calls"

# Run the official installer handoff with an offline download stub.
mv "$marker" "$fixture/old-marker"
mv "$standard/bin/brew" "$fixture/saved-brew"
cat >"$tools/curl" <<'STUB'
#!/bin/bash
[[ -z ${FAIL_DOWNLOAD:-} ]] || exit 18
while [[ $1 != --output ]]; do shift; done
cat >"$2" <<'INSTALLER'
set -eu
[[ $HOMEBREW_NO_SUDO == 1 && $HOMEBREW_PREFIX == "$TEST_STANDARD" ]]
[[ -z ${FAIL_BOOTSTRAP:-} ]] || exit 25
/bin/mkdir -p "$TEST_STANDARD/bin"
[[ -n ${SKIP_INSTALL:-} ]] || cp "$TEST_BREW_TEMPLATE" "$TEST_STANDARD/bin/brew"
INSTALLER
STUB
chmod +x "$tools/curl"
rmdir "$standard/bin"
ln -s "$fixture/global-bin" "$standard/bin"
reject 1 "$standard/bin points outside" 'Resolve the link' "${entry[@]}"
[[ -L $standard/bin && -x $fixture/global-bin/neighbor && ! -e $fixture/global-bin/brew ]]
[[ $(cat "$fixture/global-bin/neighbor") == 'unrelated executable' ]]
unlink "$standard/bin"
mkdir "$standard/bin"
if ((EUID != 0)); then
  chmod 0555 "$standard"
  reject 1 'with sudo disabled' 'Ask the administrator to make' "${entry[@]}"
  run "${entry[@]}" --dry-run
  grep -Fq 'Ask the administrator to make' "$stderr"
  chmod 0755 "$standard"
fi
reject 1 'Cannot stage the installer' 'Set TMPDIR' TMPDIR="$fixture/missing" "${entry[@]}"
reject 18 'Download failed' 'Check access' FAIL_DOWNLOAD=1 "${entry[@]}"
reject 25 'Installer failed' 'rerun setup/homebrew.sh' FAIL_BOOTSTRAP=1 "${entry[@]}"
reject 1 "Installer finished but $standard/bin/brew is missing" 'Set HOMEBREW_BREW_FILE' \
  SKIP_INSTALL=1 "${entry[@]}"
run HOMEBREW_PREFIX="$standard" "${entry[@]}"
[[ $(tail -1 "$calls") == "$standard/bin/brew"$'\tbundle --global --no-upgrade' ]]

# Continue from a fresh parent shell that cannot find a system Stow.
mv "$fixture/uname" "$tools/uname"
cat >"$tools/sudo" <<'STUB'
#!/bin/bash
set -eu
[[ $# == 8 && $1 == -- && $2 == /bin/sh && $3 == -c && $5 == sh ]]
[[ $6 == "$TEST_STANDARD" && $7 == "$EUID" && $8 == "$(/usr/bin/id -g)" ]]
printf 'sudo %s\n' "$6" >>"$TEST_CALLS"
[[ -z ${FAIL_SUDO:-} ]] || exit 29
# Simulate administrator access to the fixture and run the actual preparation command.
/bin/chmod 0755 "$TEST_PREFIX_PARENT"
shift
exec "$@"
STUB
chmod +x "$tools/sudo"
for command_name in bash cat cp dirname ln mktemp rm; do
  ln -s "$(type -P "$command_name")" "$tools/$command_name"
done
for platform in Linux Darwin; do
  continuation_home="$fixture/$platform home"
  case "$platform" in
    Linux)
      prefix_parent="$fixture/Linux/home"
      continuation_prefix="$prefix_parent/linuxbrew/.linuxbrew"
      ;;
    Darwin)
      prefix_parent="$fixture/Darwin/opt"
      continuation_prefix="$prefix_parent/homebrew"
      ;;
  esac
  mkdir -p "$continuation_home" "$prefix_parent"
  continuation=(HOME="$continuation_home" PATH="$tools" TEST_STANDARD="$continuation_prefix"
    TEST_PLATFORM="$platform" TEST_ARCH=arm64 TEST_PREFIX_PARENT="$prefix_parent")
  : >"$calls"
  if ((EUID != 0)); then
    chmod 0555 "$prefix_parent"
    run "${continuation[@]}" "${entry[@]}" --dry-run
    grep -Fq 'Would use sudo to create' "$stderr"
    [[ ! -e $continuation_prefix && ! -s $calls ]]
    reject 29 'Could not create' 'Check sudo access' \
      "${continuation[@]}" FAIL_SUDO=1 "${entry[@]}"
    [[ ! -e $continuation_prefix && $(cat "$calls") == "sudo $continuation_prefix" ]]
    : >"$calls"
  fi

  # shellcheck disable=SC2016 # The fixture shell expands its own variables.
  run "${continuation[@]}" "$BASH" -c '
      set -eu
      "$BASH" "$1"
      [[ -x "$TEST_STANDARD/bin/stow" ]]
      status=0
      "$2" deploy --dry-run --package brew || status=$?
      [[ $status == 127 ]]

      # Initialize the caller as documented in stow.md.
      brew_bin="$TEST_STANDARD/bin/brew"
      brew_prefix=$("$brew_bin" --prefix)
      export PATH="$brew_prefix/bin:$PATH"
      [[ $(command -v stow) == "$brew_prefix/bin/stow" ]]
      "$2" deploy --dry-run --package brew
    ' bash "$repo/setup/homebrew.sh" "$repo/setup/stow.sh" || {
    cat "$stderr" >&2
    exit 1
  }
  if ((EUID != 0)); then
    [[ $(grep -c '^sudo ' "$calls") == 1 ]]
  fi
  grep -Fq 'Required command not found: stow' "$stderr"
  grep -Fq 'Dry run complete; no changes were applied.' "$stderr"
done

printf 'Personal Homebrew setup fixture passed.\n'
