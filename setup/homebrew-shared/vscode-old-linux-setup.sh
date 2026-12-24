#!/usr/bin/env bash
# Prepare the remote user's VS Code Server runtime on older x86-64 Linux hosts.

set -euo pipefail

fail() {
  printf '%s: %s\n' "${0##*/}" "$*" >&2
  exit 1
}

commit=${1:-}
if (($# > 1)) || [[ $# == 1 && ! $commit =~ ^[0-9a-f]{40}$ ]]; then
  printf 'Usage: %s [COMMIT_SHA]\n' "${0##*/}" >&2
  exit 2
fi
[[ $(uname -s) == Linux && $(uname -m) == x86_64 ]] ||
  fail 'Run this as the Remote SSH user on Linux x86_64.'

opt="/home/linuxbrew/.linuxbrew/opt"
glibc="$opt/glibc/lib"
gcc="$opt/gcc/lib/gcc/current"
linker="$glibc/ld-linux-x86-64.so.2"
patchelf="$opt/patchelf/bin/patchelf"
for file in "$linker" "$glibc/libc.so.6" "$gcc/libstdc++.so.6" "$patchelf"; do
  [[ -f $file && -r $file ]] ||
    fail "Missing $file. Ask the administrator to check glibc, gcc and patchelf in shared Homebrew."
done

config="${HOME:?HOME must be set}/.config/homebrew-shared"
runtime="$config/vscode"
mkdir -p -- "$config"
stage=$(mktemp -d "$config/.vscode.XXXXXXXX")
trap 'rm -rf -- "$stage"' EXIT

cat >"$stage/env.sh" <<EOF
export VSCODE_SERVER_CUSTOM_GLIBC_LINKER="$linker"
export VSCODE_SERVER_CUSTOM_GLIBC_PATH="$glibc:$gcc"
export VSCODE_SERVER_PATCHELF_PATH="\$HOME/.config/homebrew-shared/vscode/patchelf"
EOF

# The brewed patchelf itself needs the newer loader and C++ runtime.
cat >"$stage/patchelf" <<EOF
#!/bin/bash
exec "\$VSCODE_SERVER_CUSTOM_GLIBC_LINKER" \\
  --library-path "\$VSCODE_SERVER_CUSTOM_GLIBC_PATH" "$patchelf" "\$@"
EOF
chmod 700 "$stage/patchelf"
# shellcheck source=/dev/null
source "$stage/env.sh"
version=$("$stage/patchelf" --version) || fail "Cannot run $patchelf with $linker."
if [[ ! $version =~ ^patchelf\ ([0-9]+)\.([0-9]+) ]] ||
  ((BASH_REMATCH[1] == 0 && BASH_REMATCH[2] < 18)); then
  fail "Expected patchelf 0.18 or newer, got: $version"
fi
printf '%s\n' "$version"

# Publish the pair together, preserving local edits on subsequent runs.
if [[ ! -e $runtime && ! -L $runtime ]]; then
  mv -nT -- "$stage" "$runtime"
fi
if [[ -d $stage ]]; then
  if [[ -L $runtime || ! -x $runtime/patchelf ]] ||
    ! cmp -s "$stage/env.sh" "$runtime/env.sh" ||
    ! cmp -s "$stage/patchelf" "$runtime/patchelf"; then
    fail "Conflicting runtime at $runtime. Review it and move it aside before retrying."
  fi
fi
cat <<'EOF'
To enable the runtime for Remote SSH, add the following before the non-interactive return
in this host's ~/.bashrc. If ~/.bashrc is a Stow symlink, replace the link with a local
copy before editing it.

  if [[ -r "$HOME/.config/homebrew-shared/vscode/env.sh" ]]; then
    source "$HOME/.config/homebrew-shared/vscode/env.sh"
  fi
EOF

if [[ -n $commit ]]; then
  setup=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
  PATH="$opt/curl/bin:$PATH" bash "$setup/vscode-server.sh" "$commit"
  server="${VSCODE_AGENT_FOLDER:-"$HOME/.vscode-server"}/cli/servers/Stable-$commit/server"
  "$server/bin/code-server" --version
  "$server/node" --version
  [[ $("$VSCODE_SERVER_PATCHELF_PATH" --print-interpreter "$server/node") == "$linker" &&
  $("$VSCODE_SERVER_PATCHELF_PATH" --print-rpath "$server/node") == "$glibc:$gcc" ]] ||
    fail "VS Code Server failed to patch $server/node. Check the launcher output above."
fi
