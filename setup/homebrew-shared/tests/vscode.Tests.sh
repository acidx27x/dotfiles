#!/usr/bin/env bash

set -euo pipefail

repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../.." && pwd -P)
fixture=$(mktemp -d)
trap 'rm -rf -- "$fixture"' EXIT
export HOME="$fixture/home with spaces"
export VSCODE_AGENT_FOLDER="$HOME/custom agent"
unset VSCODE_SERVER_CUSTOM_GLIBC_LINKER VSCODE_SERVER_CUSTOM_GLIBC_PATH VSCODE_SERVER_PATCHELF_PATH
commit=0123456789abcdef0123456789abcdef01234567
server="$VSCODE_AGENT_FOLDER/cli/servers/Stable-$commit/server"
runtime="$HOME/.config/homebrew-shared/vscode"
setup="$fixture/checkout copy/setup"
relative_script=homebrew-shared/vscode-old-linux-setup.sh
script="$setup/$relative_script"
opt="$fixture/shared brew/opt"
glibc="$opt/glibc/lib"
gcc="$opt/gcc/lib/gcc/current"
mkdir -p "$server/bin" "$setup/homebrew-shared" "$glibc" "$gcc" "$opt/patchelf/bin"
cp "$repo/bash/.bashrc" "$fixture/deployed.bashrc"
ln -s "$fixture/deployed.bashrc" "$HOME/.bashrc"
cp "$repo/setup/vscode-server.sh" "$setup/"
sed "s|/home/linuxbrew/\.linuxbrew/opt|$opt|g" "$repo/setup/$relative_script" >"$script"

reject() {
  local status=0
  bash "$script" "$@" >"$fixture/log" 2>&1 || status=$?
  ((status != 0))
}

# Require the loader even for --version. The brewed executable cannot run directly.
touch "$glibc/libc.so.6" "$opt/patchelf/bin/patchelf"
cat >"$glibc/ld-linux-x86-64.so.2" <<'STUB'
#!/bin/bash
set -eu
opt=${0%/glibc/lib/*}
[[ $1 == --library-path && $2 == "$opt/glibc/lib:$opt/gcc/lib/gcc/current" ]]
[[ $3 == "$opt/patchelf/bin/patchelf" ]]
shift 3
case $1 in
  --version) printf 'patchelf %s\n' "${TEST_VERSION:-0.19.3}" ;;
  --set-interpreter) printf '%s\n' "$2" >"$3.interpreter" ;;
  --set-rpath) printf '%s\n' "$2" >"$3.rpath" ;;
  --print-interpreter) cat "$2.interpreter" ;;
  --print-rpath) cat "$2.rpath" ;;
  *) exit 2 ;;
esac
STUB
chmod +x "$glibc/ld-linux-x86-64.so.2"
reject bad-commit
grep -q 'Usage:' "$fixture/log"
reject
grep -Fq 'libstdc++.so.6' "$fixture/log"
touch "$gcc/libstdc++.so.6"
TEST_VERSION=0.17.2 reject
grep -Fq '0.18' "$fixture/log"
[[ ! -e $runtime ]]

bash "$script" >"$fixture/setup.log"
[[ $(readlink "$HOME/.bashrc") == "$fixture/deployed.bashrc" ]]
# shellcheck disable=SC2016
bash --noprofile --norc -ec '
  source "$HOME/.bashrc"
  [[ -z ${VSCODE_SERVER_CUSTOM_GLIBC_LINKER+x} &&
    -z ${VSCODE_SERVER_CUSTOM_GLIBC_PATH+x} &&
    -z ${VSCODE_SERVER_PATCHELF_PATH+x} ]]
'

# Apply the printed opt-in to a local copy of the deployed startup file.
mv "$HOME/.bashrc" "$fixture/stow-link"
{
  sed -n '/^  if \[\[ -r /,/^  fi$/p' "$fixture/setup.log"
  cat "$fixture/deployed.bashrc"
} >"$HOME/.bashrc"
# shellcheck disable=SC2016
env -u LD_LIBRARY_PATH EXPECTED_LINKER="$glibc/ld-linux-x86-64.so.2" \
  EXPECTED_LIBRARIES="$glibc:$gcc" bash --noprofile --norc -ec '
  before=$PATH
  source "$HOME/.bashrc"
  [[ $PATH == "$before" && -z ${LD_LIBRARY_PATH+x} ]]
  [[ $VSCODE_SERVER_CUSTOM_GLIBC_LINKER == "$EXPECTED_LINKER" ]]
  [[ $VSCODE_SERVER_CUSTOM_GLIBC_PATH == "$EXPECTED_LIBRARIES" ]]
  [[ $VSCODE_SERVER_PATCHELF_PATH == "$HOME/.config/homebrew-shared/vscode/patchelf" ]]
  [[ $("$VSCODE_SERVER_PATCHELF_PATH" --version) == "patchelf 0.19.3" ]]
'

# Reuse the preinstalled payload. Detect a launcher that reports success after a failed patch.
printf '{"commit":"%s"}\n' "$commit" >"$server/product.json"
cat >"$server/node" <<'STUB'
#!/bin/sh
test "$1" = --version
STUB
chmod +x "$server/node"
cp "$server/node" "$VSCODE_AGENT_FOLDER/code-$commit"
cp "$server/node" "$server/bin/code-server"
reject "$commit"
grep -Fq 'failed to patch' "$fixture/log"
cat >"$server/bin/code-server" <<'STUB'
#!/bin/bash
set -eu
[[ $1 == --version ]]
node=${0%/bin/code-server}/node
"$VSCODE_SERVER_PATCHELF_PATH" --set-rpath "$VSCODE_SERVER_CUSTOM_GLIBC_PATH" "$node"
"$VSCODE_SERVER_PATCHELF_PATH" --set-interpreter "$VSCODE_SERVER_CUSTOM_GLIBC_LINKER" "$node"
STUB
bash "$script" "$commit"
printf '# Local change\n' >>"$runtime/env.sh"
reject
grep -Fq 'Conflicting runtime' "$fixture/log"
grep -Fxq '# Local change' "$runtime/env.sh"
cmp "$fixture/deployed.bashrc" "$repo/bash/.bashrc"
printf '%s\n' 'Shared VS Code runtime tests passed.'
