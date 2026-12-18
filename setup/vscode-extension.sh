#!/usr/bin/env bash

set -euo pipefail

fail() {
  printf '%s: %s\n' "${0##*/}" "$*" >&2
  exit 1
}

usage() {
  printf 'Usage: %s PUBLISHER.NAME[@VERSION] | HTTPS_URL\n' "${0##*/}" >&2
  exit 2
}

target_platform() {
  local os arch
  case $(uname -s) in
    Linux)
      os=linux
      [[ ! -f /etc/alpine-release ]] || os=alpine
      ;;
    Darwin) os=darwin ;;
    MINGW* | MSYS* | CYGWIN*) os=win32 ;;
    *) fail 'Unknown platform. Supply a direct HTTPS URL for the VSIX.' ;;
  esac
  # An emulated VS Code process may use a different architecture than Bash.
  arch=$(sed -n '3p' <<<"$editor_info")
  case ${arch:-$(uname -m)} in
    x64 | x86_64 | amd64) arch=x64 ;;
    aarch64 | arm64) arch=arm64 ;;
    arm | armv7l) arch=armhf ;;
    *) fail 'Unknown architecture. Supply a direct HTTPS URL for the VSIX.' ;;
  esac
  printf '%s-%s\n' "$os" "$arch"
}

fetch() {
  curl -q --fail --silent --show-error --location --globoff --compressed --retry 3 \
    --connect-timeout 10 --proto '=https' --proto-redir '=https' "$@"
}

engine_requirement() {
  jq -er '.engines.vscode | select(type == "string" and length > 0)' "$@"
}

engine_compatible() {
  # VS Code accepts exact, wildcard, caret and >= ranges, not arbitrary npm ranges.
  # The CLI still validates build-date constraints, which --version does not expose.
  jq -en --arg editor "${editor_version%%-*}" --arg engine "$1" '
    ($editor | split(".") | map(tonumber)) as $current
    | ($engine | gsub("^\\s+|\\s+$"; "")) as $required
    | if $required == "*" then true
      else
        ($required | capture(
          "^(?<op>\\^|>=)?(?<major>[0-9]+|x)\\.(?<minor>[0-9]+|x)\\.(?<patch>[0-9]+|x)(-.*)?$"
        ) // null) as $range
        | if $range == null or $range.major == "x"
            or ($range.major == "0" and $range.minor == "x") then false
          else
            ([$range.major, $range.minor, $range.patch]
              | map(if . == "x" then 0 else tonumber end)) as $minimum
            | if $range.op == ">=" then $current >= $minimum
              elif $current[0] == 1 and $minimum[0] == 0
                  and ($range.op == "^" or $range.patch == "x") then true
              elif $current < $minimum or $current[0] != $minimum[0] then false
              elif $current[1] != $minimum[1] then
                $range.minor == "x" or ($range.op == "^" and $minimum[0] != 0)
              elif $current[2] != $minimum[2] then
                $range.patch == "x" or $range.op == "^"
              else true
              end
          end
      end
  ' >/dev/null
}

marketplace_asset() {
  local query candidates release base target engine manifest_url
  # Gallery flags: versions (1), properties (16), validated only (32), asset URIs (128).
  query=$(jq -nc --arg id "$id" '{
    filters: [{pageNumber: 1, pageSize: 1, criteria: [
      {filterType: 7, value: $id},
      {filterType: 8, value: "Microsoft.VisualStudio.Code"}
    ]}],
    assetTypes: [],
    flags: 177
  }')
  fetch --output "$tmp/gallery.json" --header 'Content-Type: application/json' \
    --header 'Accept: application/json;api-version=3.0-preview.1' --data "$query" \
    'https://marketplace.visualstudio.com/_apis/public/gallery/extensionquery' ||
    fail "Cannot query Marketplace for $id. Retry or supply a direct VSIX URL."

  # Prefer a native build over the universal package at the same version.
  candidates=$(jq -er --arg id "$id" --arg platform "$platform" --arg version "$version" '
    def prerelease:
      any(.properties[]?; .key == "Microsoft.VisualStudio.Code.PreRelease"
          and (.value | tostring) == "true");
    .results[0].extensions[]
    | select((.publisher.publisherName + "." + .extensionName | ascii_downcase)
             == ($id | ascii_downcase))
    | .versions
    | map(select(.targetPlatform == $platform or (.targetPlatform // "universal") == "universal"))
    | map(select(.version | test("^[0-9]+[.][0-9]+[.][0-9]+$")))
    | map(select(if $version == "" then prerelease | not else .version == $version end))
    | map(select(.fallbackAssetUri))
    | sort_by([(.version | split(".") | map(tonumber)), .targetPlatform == $platform])
    | reverse[]
    | [.version, .fallbackAssetUri, (.targetPlatform // "universal"),
       ([.properties[]? | select(.key == "Microsoft.VisualStudio.Code.Engine") | .value]
        | first // "")]
    | @tsv
  ' "$tmp/gallery.json") || fail "No matching Marketplace release for $1 on $platform."

  while IFS=$'\t' read -r release base target engine; do
    if [[ -z $engine ]]; then
      # Some older releases omit the engine property from the gallery response.
      manifest_url="$base/Microsoft.VisualStudio.Code.Manifest"
      [[ $target != "$platform" ]] || manifest_url+="?targetPlatform=$platform"
      fetch --output "$tmp/manifest.json" "$manifest_url" ||
        fail "Cannot read engine requirement for $id@$release."
      engine=$(engine_requirement "$tmp/manifest.json") ||
        fail "Missing engines.vscode for $id@$release."
    fi
    if engine_compatible "$engine"; then
      printf '%s\t%s\t%s\n' "$release" "$base" "$target"
      return
    fi
    if [[ -n $version ]]; then
      printf '%s@%s requires VS Code %s (current: %s).\n' \
        "$id" "$release" "$engine" "$editor_version" >&2
    fi
  done <<<"$candidates"
  fail "No compatible Marketplace release for $1 on $platform (VS Code $editor_version)."
}

list_extensions() {
  "$code_cli" --list-extensions --show-versions | tr -d '\r'
}

skip_installed() {
  if grep -Fxiq -- "$1" <<<"$installed"; then
    printf 'Already installed: %s\n' "$1"
    exit 0
  fi
}

(($# == 1)) || usage
name='[A-Za-z0-9][A-Za-z0-9_-]*'
id='' version=''
if [[ $1 =~ ^($name\.$name)(@([0-9]+\.[0-9]+\.[0-9]+))?$ ]]; then
  id=${BASH_REMATCH[1]}
  version=${BASH_REMATCH[3]:-}
elif [[ ! $1 =~ ^https://[^/[:space:]]+/[^[:space:]]+$ ]]; then
  usage
fi

code_cli=$(type -P code) || fail 'Open a VS Code terminal with code on PATH.'
installed=$(list_extensions) || fail 'Cannot list installed VS Code extensions.'
[[ $installed != null ]] || fail 'Cannot reach the VS Code extension service.'
[[ -z $version ]] || skip_installed "$id@$version"
for tool in curl jq unzip; do
  type -P "$tool" >/dev/null || fail "Install $tool and retry."
done
editor_info=$("$code_cli" --version | tr -d '\r') || fail 'Cannot read the VS Code version.'
editor_version=${editor_info%%$'\n'*}
[[ $editor_version =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[^[:space:]]+)?$ ]] ||
  fail "Cannot determine the VS Code version: $editor_version"

tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
vsix="$tmp/extension.vsix"
url=$1
if [[ -n $id ]]; then
  platform=$(target_platform)
  asset=$(marketplace_asset "$1")
  IFS=$'\t' read -r release base target <<<"$asset"
  [[ -n $version ]] || skip_installed "$id@$release"
  url="$base/Microsoft.VisualStudio.Services.VSIXPackage?redirect=true"
  if [[ $target == "$platform" ]]; then
    url+="&targetPlatform=$platform"
  fi
  printf 'Downloading %s@%s (%s)\n' "$id" "$release" "${target:-universal}"
fi

fetch --output "$vsix" "$url" || fail 'Failed to download the VSIX.'
manifest=$(unzip -p "$vsix" extension/package.json) ||
  fail 'Invalid VSIX or missing extension/package.json.'
package=$(jq -ej '
  select(.publisher and .name and .version) | "\(.publisher).\(.name)@\(.version)"
' <<<"$manifest") ||
  fail 'Invalid VSIX or missing extension/package.json.'
if [[ -n $id ]]; then
  grep -Fxiq -- "$id@$release" <<<"$package" ||
    fail "Expected $id@$release, received $package."
else
  skip_installed "$package"
fi
engine=$(engine_requirement <<<"$manifest") || fail "$package is missing engines.vscode."
engine_compatible "$engine" ||
  fail "$package requires VS Code $engine (current: $editor_version)."

if [[ -n $version || -z $id ]]; then
  "$code_cli" --install-extension "$vsix" --force
else
  "$code_cli" --install-extension "$vsix"
fi
installed=$(list_extensions) || fail 'Cannot verify the installed extension.'
grep -Fxiq -- "$package" <<<"$installed" ||
  fail "VS Code did not report $package. Check the extension log."
printf 'Installed: %s\n' "$package"
