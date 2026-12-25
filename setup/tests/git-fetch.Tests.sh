#!/usr/bin/env bash
# Check ordinary fetches with the deployed Git configuration and two local remotes.
set -euo pipefail

repo=$(cd -- "${BASH_SOURCE[0]%/*}/../.." && pwd -P)
fixture=$(mktemp -d "${TMPDIR:-/tmp}/git fetch.XXXXXXXX")
trap 'rm -rf -- "$fixture"' EXIT
ln -s "$repo/git/.gitconfig" "$fixture/.gitconfig"

fixture_git() {
  env -i PATH="$PATH" HOME="$fixture" GIT_CONFIG_NOSYSTEM=1 \
    GIT_AUTHOR_NAME=Fixture GIT_AUTHOR_EMAIL=fixture@example.org \
    GIT_COMMITTER_NAME=Fixture GIT_COMMITTER_EMAIL=fixture@example.org \
    git "$@"
}

origin="$fixture/first"
second="$fixture/second"
work="$fixture/work"
fixture_git init --quiet --initial-branch=main "$origin"
fixture_git -C "$origin" commit --quiet --allow-empty -m seed
fixture_git -C "$origin" branch obsolete
fixture_git clone --quiet "$origin" "$second"
fixture_git clone --quiet "$origin" "$work"
fixture_git -C "$work" remote add second "$second"
fixture_git -C "$work" show-ref --verify --quiet refs/remotes/origin/obsolete
fixture_git -C "$origin" branch --quiet --delete obsolete

fixture_git -C "$origin" tag -a -m origin origin-only
fixture_git -C "$second" tag -a -m second second-only
fixture_git -C "$work" tag -a -m local local-only
local_tag=$(fixture_git -C "$work" rev-parse refs/tags/local-only)
origin_tag=$(fixture_git -C "$origin" rev-parse refs/tags/origin-only)
second_tag=$(fixture_git -C "$second" rev-parse refs/tags/second-only)

assert_ref() {
  local ref=$1 expected=$2 actual
  if ! actual=$(fixture_git -C "$work" show-ref --hash --verify "$ref" 2>/dev/null) ||
    [[ $actual != "$expected" ]]; then
    printf 'Expected %s to point to %s, got %s\n' "$ref" "$expected" "${actual:-no ref}" >&2
    exit 1
  fi
}

for fetch_attempt in 1 2; do
  fixture_git -C "$work" fetch
  assert_ref refs/tags/local-only "$local_tag"
  assert_ref refs/tags/origin-only "$origin_tag"
  assert_ref refs/tags/second-only "$second_tag"
  if fixture_git -C "$work" show-ref --verify --quiet refs/remotes/origin/obsolete; then
    printf 'Fetch %s left the obsolete remote-tracking branch\n' "$fetch_attempt" >&2
    exit 1
  fi
done

fixture_git -C "$work" config --local fetch.pruneTags true
fixture_git -C "$work" fetch origin
assert_ref refs/tags/origin-only "$origin_tag"
[[ $(fixture_git -C "$work" tag --list) == origin-only ]]

printf 'Git fetch tests passed.\n'
