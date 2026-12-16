#!/usr/bin/env bash

set -euo pipefail

script=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)/vscode-extension.sh
fixture=$(mktemp -d)
trap 'rm -rf -- "$fixture"' EXIT

export FIXTURE="$fixture"
export HOME="$fixture/test home"
export TMPDIR="$fixture/temporary downloads"
export PATH="$fixture/bin:$PATH"
unset VSCODE_IPC_HOOK_CLI
mkdir -p "$fixture/bin" "$fixture/package/extension" "$HOME" "$TMPDIR"

cat >"$fixture/bin/uname" <<'STUB'
#!/usr/bin/env bash
case "$1" in
  -s) printf '%s\n' Linux ;;
  -m) printf '%s\n' aarch64 ;;
  *) exit 2 ;;
esac
STUB

cat >"$fixture/bin/curl" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail

while (($#)); do
  case "$1" in
    --data)
      data=$2
      shift
      ;;
    --output)
      output=$2
      shift
      ;;
    https://*) url=$1 ;;
  esac
  shift
done

printf '%s\n' "$url" >>"$FIXTURE/requests"
asset='Microsoft.VisualStudio.Services.VSIXPackage?redirect=true'
base='https://marketplace.visualstudio.com/_apis/public/gallery'
case "$url" in
  "$base/extensionquery")
    jq -e '.filters[0].pageSize == 1 and
      any(.filters[].criteria[]; .filterType == 7 and .value == "test.demo")' \
      <<<"$data" >/dev/null
    cp "$FIXTURE/gallery.json" "$output"
    ;;
  "https://example.test/x64/$asset&targetPlatform=linux-x64")
    if [[ ${WRONG_PACKAGE:-0} == 1 ]]; then
      cp "$FIXTURE/other.vsix" "$output"
    else
      cp "$FIXTURE/latest.vsix" "$output"
    fi
    ;;
  "https://example.test/portable/$asset") cp "$FIXTURE/older.vsix" "$output" ;;
  "https://example.test/other.vsix")
    cp "$FIXTURE/other.vsix" "$output"
    [[ ${FAIL_DOWNLOAD:-0} == 0 ]] || exit 22
    ;;
  *) printf 'Unexpected URL %s\n' "$url" >&2; exit 2 ;;
esac
STUB

cat >"$fixture/bin/code" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail

case "$1" in
  # This x64 CLI runs under emulation on an ARM host.
  --version) printf '1.100.0\nmock-commit\nx64\n' ;;
  --list-extensions)
    [[ $# == 2 && $2 == --show-versions ]]
    if [[ -n ${VSCODE_IPC_HOOK_CLI:-} ]]; then
      printf '%s\n' 'Extensions installed on SSH: fixture'
    fi
    cat "$FIXTURE/installed"
    ;;
  --install-extension)
    [[ $2 == "$TMPDIR/"*/extension.vsix && -s $2 ]]
    installed=$(unzip -p "$2" extension/package.json |
      jq -r '.publisher + "." + .name + "@" + .version')
    case $installed in
      test.demo@1.0.0) [[ ${3:-} == --force && $(cat "$FIXTURE/installed") == test.demo@2.0.0 ]] ;;
      test.demo@2.0.0) [[ $# == 2 ]] ;;
    esac
    printf '%s\n' "$installed" >>"$FIXTURE/installs"
    if [[ ${SKIP_INSTALL:-0} != 1 ]]; then
      printf '%s\n' "$installed" >"$FIXTURE/installed"
    fi
    ;;
  *) exit 2 ;;
esac
STUB
chmod +x "$fixture/bin/"{uname,curl,code}

cat >"$fixture/gallery.json" <<'JSON'
{
  "results": [{
    "extensions": [{
      "publisher": {"publisherName": "test"},
      "extensionName": "demo",
      "versions": [
        {
          "version": "2.1.0", "targetPlatform": "linux-x64",
          "fallbackAssetUri": "https://example.test/prerelease",
          "properties": [{"key": "Microsoft.VisualStudio.Code.PreRelease", "value": "true"}]
        },
        {"version": "2.2.0", "targetPlatform": "linux-arm64",
         "fallbackAssetUri": "https://example.test/arm64"},
        {"version": "2.0.0", "targetPlatform": "linux-x64",
         "fallbackAssetUri": "https://example.test/x64"},
        {"version": "2.0.0", "fallbackAssetUri": "https://example.test/generic"},
        {"version": "1.0.0", "fallbackAssetUri": "https://example.test/portable"}
      ]
    }]
  }]
}
JSON

make_package() {
  printf '{"publisher":"test","name":"%s","version":"%s"}\n' "$2" "$3" \
    >"$fixture/package/extension/package.json"
  (cd -- "$fixture/package" && zip -q "$fixture/$1.vsix" extension/package.json)
}
make_package latest demo 2.0.0
make_package older demo 1.0.0
make_package other other 3.0.0

: >"$fixture/installed"
: >"$fixture/requests"
: >"$fixture/installs"
reject() {
  local expected=$1 status=0
  shift
  "$@" >"$fixture/log" 2>&1 || status=$?
  if ((status == 0)) || [[ $expected != any && $status != "$expected" ]]; then
    cat "$fixture/log" >&2
    printf 'Unexpected exit status %s from %s\n' "$status" "$*" >&2
    exit 1
  fi
  [[ -z $(find "$TMPDIR" -mindepth 1 -print) ]]
}

reject 2 "$script"
reject 2 "$script" demo
reject 2 "$script" test.demo@
reject 2 "$script" http://example.test/other.vsix
reject 2 "$script" test.demo extra
[[ ! -s $fixture/requests && ! -s $fixture/installs ]]

"$script" test.demo
[[ $(cat "$fixture/installed") == test.demo@2.0.0 ]]
"$script" test.demo@1.0.0
[[ $(cat "$fixture/installed") == test.demo@1.0.0 ]]
: >"$fixture/requests"
"$script" test.demo@1.0.0
[[ ! -s $fixture/requests && $(wc -l <"$fixture/installs") -eq 2 ]]
reject any "$script" test.demo@9.0.0
if grep -q VSIXPackage "$fixture/requests"; then
  printf '%s\n' 'Unexpected VSIX download for installed or missing version' >&2
  exit 1
fi
reject any env WRONG_PACKAGE=1 "$script" test.demo@2.0.0
[[ $(cat "$fixture/installed") == test.demo@1.0.0 && $(wc -l <"$fixture/installs") -eq 2 ]]

: >"$fixture/installed"
: >"$fixture/requests"
direct='https://example.test/other.vsix'
reject any env FAIL_DOWNLOAD=1 "$script" "$direct"
[[ ! -s $fixture/installed && $(wc -l <"$fixture/installs") -eq 2 ]]
reject any env SKIP_INSTALL=1 "$script" "$direct"
[[ ! -s $fixture/installed && $(wc -l <"$fixture/installs") -eq 3 ]]
remote_cli="$fixture/server with spaces/bin/remote-cli"
mkdir -p "$remote_cli"
cp "$fixture/bin/code" "$remote_cli/code"
env PATH="$remote_cli:$PATH" VSCODE_IPC_HOOK_CLI="$fixture/mock socket" "$script" "$direct"
[[ $(cat "$fixture/installed") == test.other@3.0.0 ]]
[[ $(cat "$fixture/requests") == "$direct"$'\n'"$direct"$'\n'"$direct" ]]
[[ -z $(find "$TMPDIR" -mindepth 1 -print) ]]

printf '%s\n' 'VS Code extension installer tests passed.'
