#!/usr/bin/env bash

set -euo pipefail

script=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)/vscode-server.sh
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
export HOME="$tmp/home with spaces"
unset VSCODE_AGENT_FOLDER
export FIXTURE="$tmp"
export PATH="$tmp/bin:$PATH"

commit=0123456789abcdef0123456789abcdef01234567
export COMMIT="$commit"
mkdir -p "$HOME" "$tmp/bin" "$tmp/payload/server/bin" "$tmp/payload/cli"
printf '#!/bin/sh\nexit 0\n' >"$tmp/payload/cli/code"
cp "$tmp/payload/cli/code" "$tmp/payload/server/node"
cp "$tmp/payload/cli/code" "$tmp/payload/server/bin/code-server"
chmod +x "$tmp/payload/cli/code" "$tmp/payload/server/node" "$tmp/payload/server/bin/code-server"
printf '{"commit":"%s"}\n' "$commit" >"$tmp/payload/server/product.json"
tar -czf "$tmp/cli.tar.gz" -C "$tmp/payload/cli" code
tar -czf "$tmp/server.tar.gz" -C "$tmp/payload" server

cat >"$tmp/bin/uname" <<'STUB'
#!/usr/bin/env bash
case "$1" in
  -s) printf '%s\n' "${TEST_OS:-Linux}" ;;
  -m) printf '%s\n' "${TEST_ARCH:-x86_64}" ;;
  *) exit 1 ;;
esac
STUB

cat >"$tmp/bin/curl" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
while (($#)); do
  case "$1" in
    --output)
      output=$2
      shift
      ;;
    https://*) url=$1 ;;
  esac
  shift
done
printf '%s\n' "$url" >>"$FIXTURE/requests"
case "$url" in
  "https://update.code.visualstudio.com/commit:$COMMIT/cli-alpine-"*/stable)
    cp "$FIXTURE/cli.tar.gz" "$output"
    ;;
  "https://update.code.visualstudio.com/commit:$COMMIT/server-linux-"*/stable)
    if [[ ${FAIL_SERVER:-0} == 1 ]]; then
      exit 22
    fi
    cp "$FIXTURE/server.tar.gz" "$output"
    ;;
  *) exit 1 ;;
esac
STUB
chmod +x "$tmp/bin/uname" "$tmp/bin/curl"

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

agent="$HOME/.vscode-server"
server="$agent/cli/servers/Stable-$commit/server"
cli="$agent/code-$commit"

if "$script" invalid; then
  fail 'accepted invalid commit'
fi
if TEST_OS=Darwin "$script" "$commit"; then
  fail 'accepted unsupported OS'
fi
if TEST_ARCH=i686 "$script" "$commit"; then
  fail 'accepted unsupported architecture'
fi

if FAIL_SERVER=1 "$script" "$commit"; then
  fail 'accepted failed download'
fi
[[ ! -e $cli && ! -e $server ]] || fail 'published partial download'
[[ -z $(find "$agent" -name '.vscode-install.*' -print) ]] || fail 'left temporary files'

"$script" "$commit"
[[ -x $cli && -x $server/node && -x $server/bin/code-server ]] || fail 'missing payload'
grep -Fxq "https://update.code.visualstudio.com/commit:$commit/cli-alpine-x64/stable" \
  "$tmp/requests"
grep -Fxq "https://update.code.visualstudio.com/commit:$commit/server-linux-x64/stable" \
  "$tmp/requests"

before=$(wc -l <"$tmp/requests")
"$script" "$commit"
[[ $(wc -l <"$tmp/requests") == "$before" ]] || fail 'downloaded again on retry'

# An existing CLI is kept while a missing server is restored.
mv -- "$server" "$tmp/saved-server"
"$script" "$commit"
[[ -x $server/node ]] || fail 'missing restored server'
[[ $(wc -l <"$tmp/requests") == $((before + 1)) ]] || fail 'downloaded existing CLI'

# Refuse to overwrite an incomplete or mismatched server.
printf '{"commit":"different"}\n' >"$server/product.json"
if "$script" "$commit"; then
  fail 'overwrote mismatched server'
fi
grep -Fq '"different"' "$server/product.json" || fail 'modified existing server'

export VSCODE_AGENT_FOLDER="$tmp/custom agent"
TEST_ARCH=aarch64 "$script" "$commit"
[[ -x $VSCODE_AGENT_FOLDER/code-$commit ]] || fail 'missing ARM64 CLI'
grep -Fxq "https://update.code.visualstudio.com/commit:$commit/cli-alpine-arm64/stable" \
  "$tmp/requests"
grep -Fxq "https://update.code.visualstudio.com/commit:$commit/server-linux-arm64/stable" \
  "$tmp/requests"

# Reject a mismatched downloaded payload before publishing either artifact.
export VSCODE_AGENT_FOLDER="$tmp/mismatched archive"
printf '{"commit":"different"}\n' >"$tmp/payload/server/product.json"
tar -czf "$tmp/server.tar.gz" -C "$tmp/payload" server
if "$script" "$commit"; then
  fail 'accepted archive with mismatched commit'
fi
[[ ! -e $VSCODE_AGENT_FOLDER/code-$commit ]] || fail 'published CLI after bad download'
[[ ! -e $VSCODE_AGENT_FOLDER/cli/servers/Stable-$commit/server ]] || fail 'published bad server'

printf '%s\n' 'VS Code Server tests passed.'
