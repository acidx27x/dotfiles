#!/usr/bin/env bash
# Exercise snapshot validation and restore target updates through the browser.
set -euo pipefail

repo=$(cd -- "${BASH_SOURCE[0]%/*}/../.." && pwd -P)
browser="$repo/tmux/.config/tmux/scripts/snapshots.sh"
fixture=$(mktemp -d "${TMPDIR:-/tmp}/tmux snapshots.XXXXXXXX")
trap 'rm -rf -- "$fixture"' EXIT

mkdir "$fixture/bin"
printf 'window\taudit\t1\t:shell\t1\t:*\t80x24\npane\taudit\t1\t1\t:*\t0\t:/tmp\t1\t:bash\n' \
  >"$fixture/layout"
cat >"$fixture/bin/helpers.sh" <<'SH'
persist_dir() { printf '%s\n' "$HOME"; }
last_session_file() { printf '%s/%s_last\n' "$HOME" "$1"; }
_unsanitize_session_from_path() { printf '%s\n' "$1"; }
snapshot_companion_file() { printf '%s_pane_contents.tgz\n' "${1%.*}"; }
SH
cat >"$fixture/bin/tmux" <<'SH'
#!/bin/bash
case "$*" in
  'show-option -gqv @persist-save-script-path') printf '%s\n' "$HOME/../bin/save" ;;
  'show-option -gqv @persist-restore-script-path') printf '%s\n' "$HOME/../bin/restore" ;;
  'wait-for -L persist-picker') printf '%s\n' "$PPID" >"$HOME/picker-lock" ;;
  'wait-for -U persist-picker') rm -- "$HOME/picker-lock" ;;
  'wait-for -L persist-save' | 'wait-for -U persist-save') ;;
  *) exit 99 ;;
esac
SH
cat >"$fixture/bin/fzf" <<'SH'
#!/bin/bash
if [[ -f "$HOME/picked" ]]; then
  printf '%s\n' "$@" >"$HOME/second-picker"
  cat >/dev/null
  exit 130
fi
: >"$HOME/picked"
printf 'enter\n'
awk -F '\t' -v selected="$PICK" '$1 == selected { print; found = 1 } END { exit !found }'
SH
cat >"$fixture/bin/restore" <<'SH'
#!/bin/bash
set -eu
last="$HOME/${1}_last"
[[ -f "$HOME/picker-lock" ]] || exit 99
[[ "$(readlink "$last")" == "$PICK" ]] || exit 99
tar xzOf "$last" ./layout >/dev/null
printf '%s\n' "$1" >"$HOME/restore-called"
case "$SCENARIO" in
  concurrent)
    cp "$HOME/../layout" "$HOME/$NEWEST"
    ln -sfn -- "$NEWEST" "$last"
    printf 'new hash\n' >"$last.hash"
    ;;
  hangup)
    # Signal only the picker subshell that acquired this fixture lock.
    [[ $PPID == "$(cat "$HOME/picker-lock")" ]] || exit 99
    kill -s HUP "$PPID"
    ;;
  success) exit 0 ;;
esac
exit 17
SH
touch "$fixture/bin/save"
chmod +x "$fixture"/bin/{tmux,fzf,save,restore}

old=audit_20261209T180000.txt
selected=audit_20261208T180000.tgz
newest=audit_20261210T180000.txt
for scenario in previous absent concurrent hangup success corrupt; do
  target_home="$fixture/$scenario restore"
  mkdir "$target_home"
  last="$target_home/audit_last"
  expected=$old expected_status=17 expected_hash=''
  if [[ $scenario != absent ]]; then
    cp "$fixture/layout" "$target_home/$old"
    ln -s "$old" "$last"
    printf 'old hash\n' >"$last.hash"
  fi
  tar czf "$target_home/$selected" -C "$fixture" ./layout
  case "$scenario" in
    absent) expected='' ;;
    concurrent) expected=$newest expected_hash='new hash' ;;
    hangup) expected_status=129 ;;
    success) expected=$selected expected_status=0 ;;
    corrupt)
      printf 'not an archive\n' >"$target_home/$selected"
      expected_status=0 expected_hash='old hash'
      ;;
  esac

  status=0
  printf 'y\n' | env -i HOME="$target_home" PATH="$fixture/bin:/usr/bin:/bin" LC_ALL=C \
    SCENARIO="$scenario" PICK="$selected" NEWEST="$newest" \
    /bin/bash "$browser" browse audit >"$target_home/output" 2>&1 || status=$?
  if [[ $status != "$expected_status" || $(readlink "$last") != "$expected" ]]; then
    cat "$target_home/output" >&2
    printf '[FAIL] %s: expected status %s and link "%s", got %s and "%s"\n' \
      "$scenario" "$expected_status" "$expected" "$status" "$(readlink "$last")" >&2
    exit 1
  fi
  if [[ -z $expected ]]; then
    [[ ! -e "$last" && ! -L "$last" ]]
  fi
  [[ ! -e "$target_home/picker-lock" ]]
  if [[ -n $expected_hash ]]; then
    [[ $(cat "$last.hash") == "$expected_hash" ]]
  else
    [[ ! -e "$last.hash" ]]
  fi
  if [[ $scenario == corrupt ]]; then
    [[ ! -e "$target_home/restore-called" ]]
    grep -Fq 'Snapshot corrupted. Choose another snapshot.' "$target_home/second-picker"
  else
    [[ $(cat "$target_home/restore-called") == audit ]]
  fi
done
printf '[PASS] tmux snapshot restore tests completed.\n'
