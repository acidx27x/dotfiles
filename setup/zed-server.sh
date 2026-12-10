#!/usr/bin/env bash

set -euo pipefail

version=${1:-}
if (($# != 1)) || [[ ! $version =~ ^([0-9]+\.[0-9]+\.[0-9]+)\+stable\.[0-9]+\.[0-9a-f]{40}$ ]]; then
  printf 'Usage: %s VERSION+stable.BUILD.COMMIT_SHA\n' "${0##*/}" >&2
  exit 2
fi
short_version=${BASH_REMATCH[1]}

if [[ $(uname -s) != Linux ]]; then
  printf '%s\n' 'Run this on the remote Linux host or inside WSL.' >&2
  exit 1
fi

machine=$(uname -m)
case "$machine" in
  x86_64 | aarch64) arch=$machine ;;
  arm64) arch=aarch64 ;;
  *)
    printf 'Unsupported architecture: %s\n' "$machine" >&2
    exit 1
    ;;
esac

install_dir="${HOME:?HOME must be set}/.zed_server"
target="$install_dir/zed-remote-server-stable-$version"
mkdir -p -- "$install_dir"

if [[ -f $target && -x $target ]] &&
  installed_version=$("$target" version 2>/dev/null) &&
  [[ $installed_version == "$short_version" ]]; then
  printf 'Already installed: %s\n' "$target"
  exit 0
fi

tmp=$(mktemp -d "$install_dir/.zed-install.XXXXXXXX")
trap 'rm -rf -- "$tmp"' EXIT

release_url="https://github.com/zed-industries/zed/releases/download/v$short_version"
url="$release_url/zed-remote-server-linux-$arch.gz"
printf 'Downloading %s\n' "$url"
curl --fail --location --retry 3 --connect-timeout 10 --proto '=https' \
  --output "$tmp/server.gz" "$url"
gzip -dc "$tmp/server.gz" >"$tmp/server"
chmod +x "$tmp/server"

installed_version=$("$tmp/server" version)
if [[ $installed_version != "$short_version" ]]; then
  printf 'Version mismatch: expected %s, got %s\n' "$short_version" "$installed_version" >&2
  exit 1
fi

mv -fT -- "$tmp/server" "$target"
printf 'Installed: %s\n' "$target"
