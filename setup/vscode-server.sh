#!/usr/bin/env bash

set -euo pipefail

commit=${1:-}
if (($# != 1)) || [[ ! $commit =~ ^[0-9a-f]{40}$ ]]; then
  printf 'Usage: %s COMMIT_SHA\n' "${0##*/}" >&2
  exit 2
fi

if [[ $(uname -s) != Linux ]]; then
  printf '%s\n' 'Run this on the remote Linux host or inside WSL.' >&2
  exit 1
fi

machine=$(uname -m)
case "$machine" in
  x86_64) arch=x64 ;;
  aarch64 | arm64) arch=arm64 ;;
  *)
    printf 'Unsupported architecture: %s\n' "$machine" >&2
    exit 1
    ;;
esac

install_dir=${VSCODE_AGENT_FOLDER:-"${HOME:?HOME must be set}/.vscode-server"}
cli="$install_dir/code-$commit"
server_parent="$install_dir/cli/servers/Stable-$commit"
server="$server_parent/server"
release_url="https://update.code.visualstudio.com/commit:$commit"

# Check the payload without executing Node, which may need a custom glibc.
valid_server() {
  [[ -f $1/product.json && -x $1/node && -x $1/bin/code-server ]] &&
    grep -Eq "\"commit\"[[:space:]]*:[[:space:]]*\"$commit\"" "$1/product.json"
}

need_cli=1
need_server=1
if [[ -f $cli && -x $cli ]]; then
  need_cli=0
elif [[ -e $cli || -L $cli ]]; then
  printf 'Existing CLI is incomplete; move it aside and retry: %s\n' "$cli" >&2
  exit 1
fi
if valid_server "$server"; then
  need_server=0
elif [[ -e $server || -L $server ]]; then
  printf 'Existing server is incomplete or mismatched; move it aside and retry: %s\n' "$server" >&2
  exit 1
fi

if ((need_cli == 0 && need_server == 0)); then
  printf 'Already installed: %s\n' "$server"
  exit 0
fi

mkdir -p -- "$server_parent"
tmp=$(mktemp -d "$install_dir/.vscode-install.XXXXXXXX")
trap 'rm -rf -- "$tmp"' EXIT

download() {
  local url="$release_url/$1/stable"
  printf 'Downloading %s\n' "$url"
  curl --fail --location --retry 3 --connect-timeout 10 --proto '=https' \
    --proto-redir '=https' --output "$2" "$url"
}

if ((need_cli)); then
  # Remote SSH uses the Alpine CLI bundle on glibc Linux hosts as well.
  download "cli-alpine-$arch" "$tmp/cli.tar.gz"
  mkdir -- "$tmp/cli"
  tar -xzf "$tmp/cli.tar.gz" -C "$tmp/cli"
  if [[ ! -f $tmp/cli/code || ! -x $tmp/cli/code ]]; then
    printf '%s\n' 'Invalid VS Code CLI archive: missing executable code.' >&2
    exit 1
  fi
fi

if ((need_server)); then
  download "server-linux-$arch" "$tmp/server.tar.gz"
  mkdir -- "$tmp/server"
  tar -xzf "$tmp/server.tar.gz" --strip-components=1 -C "$tmp/server"
  if ! valid_server "$tmp/server"; then
    printf 'Invalid server archive or commit mismatch: %s\n' "$commit" >&2
    exit 1
  fi
fi

# Publish only complete payloads. Do not overwrite another installation.
if ((need_server)); then
  mv -nT -- "$tmp/server" "$server"
  if [[ -e $tmp/server ]]; then
    printf 'Server appeared during installation; reconnect and retry: %s\n' "$server" >&2
    exit 1
  fi
fi
if ((need_cli)); then
  mv -nT -- "$tmp/cli/code" "$cli"
  if [[ -e $tmp/cli/code ]]; then
    printf 'CLI appeared during installation; reconnect and retry: %s\n' "$cli" >&2
    exit 1
  fi
fi

printf 'Installed: %s\n' "$cli" "$server"
