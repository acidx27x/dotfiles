#!/usr/bin/env bash
# Exercise deployed interactive shell profiles using files from the working tree.
# shellcheck disable=SC2016 # The child profile expands its own environment.
set -euo pipefail

repo=$(cd -- "${BASH_SOURCE[0]%/*}/../.." && pwd -P)
fixture=$(mktemp -d "${TMPDIR:-/tmp}/shell profiles.XXXXXXXX")
trap 'rm -rf -- "$fixture"' EXIT

copy_profiles() {
  local destination=$1 path target
  shift
  while IFS= read -r -d '' path; do
    target="$destination/${path#*/}"
    mkdir -p -- "${target%/*}"
    cp -- "$repo/$path" "$target"
  done < <(git -C "$repo" ls-files -z -- "$@")
}

fail() {
  printf '[FAIL] %s: %s\n' "$shell_name" "$*" >&2
  cat "$fixture/stdout" "$fixture/stderr" >&2
  if [[ -f "$profile_home/diagnostics" ]]; then
    cat "$profile_home/diagnostics" >&2
  fi
  exit 1
}

run_profile() {
  local script=$1
  shift
  env -i HOME="$profile_home" ZDOTDIR="$profile_home" PATH="$fixture/bin" LC_ALL=C TERM=xterm \
    XDG_CONFIG_HOME="${profile_xdg:-}" \
    SHELL="$shell_bin" TMPDIR="$fixture/tmp" "$shell_bin" \
    "${shell_options[@]}" -ic "$script" shell-profile-fixture "$@" \
    >"$fixture/stdout" 2>"$fixture/stderr"
}

assert_conversion() {
  local expected_status=$1 expected_file=$2
  shift 2
  local status=0 target=${!#} format
  case "$1" in
    to-utf8-bom) format='UTF-8 with BOM' ;;
    to-utf8) format=UTF-8 ;;
    to-us-ascii) format=US-ASCII ;;
  esac
  run_profile '
    [[ -o noclobber ]] || exit 99
    "$@" 2>|"$HOME/diagnostics"
    conversion_status=$?
    [[ -o noclobber ]] || exit 99
    exit "$conversion_status"
  ' "$@" || status=$?
  [[ $status == "$expected_status" ]] || fail "$1 returned $status, expected $expected_status"
  cmp -s -- "$expected_file" "$target" || fail "$1 wrote unexpected bytes"
  printf 'Converted to %s from UTF-8: %s\n' "$format" "$target" >"$fixture/expected"
  cmp -s "$fixture/expected" "$fixture/stdout" || fail "$1 reported unexpected output"
  if ((expected_status == 0)); then
    [[ ! -s "$profile_home/diagnostics" ]] || fail "$1 emitted an unexpected diagnostic"
  else
    grep -Fq -- "$failed_input" "$profile_home/diagnostics" || fail "$1 omitted the error path"
  fi
}

check_successful_conversions() {
  local sample=$1 availability
  for availability in absent present; do
    if [[ $availability == present ]]; then
      cat >"$fixture/bin/uchardet" <<'SH'
#!/bin/sh
printf '%s\n' "$1" >>"$HOME/uchardet.calls"
printf 'UTF-8\n'
SH
      chmod +x "$fixture/bin/uchardet"
    fi
    cp "$fixture/utf8" "$sample"
    assert_conversion 0 "$fixture/bom" to-utf8-bom "$sample"
    assert_conversion 0 "$fixture/bom" to-utf8-bom "$sample"
    assert_conversion 0 "$fixture/utf8" to-utf8 "$sample"
    assert_conversion 0 "$fixture/ascii" to-us-ascii "$sample"
  done
  [[ -s "$profile_home/uchardet.calls" ]] || fail 'optional encoding detector was not called'
  rm "$fixture/bin/uchardet"
}

mkdir -p "$fixture/bin" "$fixture/tmp"
for tool in cat cp dirname file iconv mkdir mktemp mv od readlink realpath rm tail tr uconv; do
  executable=$(command -v "$tool") || {
    printf 'Missing conversion fixture dependency: %s\n' "$tool" >&2
    exit 1
  }
  ln -s "$executable" "$fixture/bin/$tool"
done
printf 'a caf\303\251\n' >"$fixture/utf8"
printf '\357\273\277a caf\303\251\n' >"$fixture/bom"
printf 'a cafe\n' >"$fixture/ascii"
printf '\000\377\001\375' >"$fixture/binary"

for shell_name in bash brush; do
  if ! shell_bin=$(command -v "$shell_name"); then
    printf '[SKIP] %s is unavailable.\n' "$shell_name"
    continue
  fi
  profile_home="$fixture/$shell_name home"
  copy_profiles "$profile_home" bash brush
  printf '# Simulate a host without Homebrew initialization.\n' \
    >"$profile_home/.config/bash/homebrew.bash"
  shell_options=(--noprofile --noediting)
  if [[ $shell_name == bash ]]; then
    shell_options+=(--rcfile "$profile_home/.bashrc")
  fi

  sample="$profile_home/sample file.txt"
  check_successful_conversions "$sample"

  sample_link="$profile_home/symlink.txt"
  ln -s "${sample##*/}" "$sample_link"
  cp "$fixture/utf8" "$sample"
  chmod 640 "$sample"
  mode_before=$(LC_ALL=C ls -ld "$sample")

  assert_conversion 0 "$fixture/bom" to-utf8-bom "$sample_link"
  printf '\357\273\277' >"$sample"
  cat "$fixture/bom" >>"$sample"
  assert_conversion 0 "$fixture/bom" to-utf8-bom "$sample"
  assert_conversion 0 "$fixture/utf8" to-utf8 "$sample_link"
  assert_conversion 0 "$fixture/ascii" to-us-ascii "$sample_link"

  # Short UTF-8 text can be guessed as a legacy encoding by uchardet.
  printf '#!/bin/sh\necho WINDOWS-1250\n' >"$fixture/bin/uchardet"
  chmod +x "$fixture/bin/uchardet"
  cp "$fixture/utf8" "$sample"
  ln "$sample" "$profile_home/other name"
  assert_conversion 0 "$fixture/ascii" to-us-ascii "$sample"
  cmp -s "$fixture/utf8" "$profile_home/other name" || fail 'changed another hard link'
  rm "$fixture/bin/uchardet"

  failed_input="$profile_home/binary file"
  cp "$fixture/binary" "$failed_input"
  for helper in to-utf8-bom to-utf8 to-us-ascii; do
    case "$helper" in
      to-utf8-bom) input=utf8 result=bom ;;
      to-utf8) input=bom result=utf8 ;;
      to-us-ascii) input=utf8 result=ascii ;;
    esac
    cp "$fixture/$input" "$sample"
    assert_conversion 1 "$fixture/$result" "$helper" "$failed_input" "$sample"
    cmp -s -- "$fixture/binary" "$failed_input" || fail "$helper changed a failed input"
  done
  [[ -L $sample_link && $(readlink "$sample_link") == "${sample##*/}" ]] ||
    fail 'conversion changed the symlink'
  mode_after=$(LC_ALL=C ls -ld "$sample")
  [[ ${mode_after%% *} == "${mode_before%% *}" ]] || fail 'conversion changed file permissions'
  printf '[PASS] %s conversion tests completed.\n' "$shell_name"
done

assert_fzf_options() {
  local expected=$1
  run_profile '
    printf "%s\n" "${FZF_DEFAULT_OPTS_FILE-unset}"
    fzf --version
  ' || fail "fzf failed with expected options path $expected"
  if grep -Eq 'FZF_DEFAULT_OPTS_FILE|fzf init failed|02-fzf\.bash source failed' "$fixture/stderr"; then
    fail 'fzf emitted an error during startup or invocation'
  fi
  printf '%s\n' "$expected" "$fzf_version" >"$fixture/expected"
  cmp -s "$fixture/expected" "$fixture/stdout" || fail "fzf did not select $expected"
}

shell_name=bash
shell_bin=$(command -v bash)
profile_home="$fixture/bash home"
shell_options=(--noprofile --noediting --rcfile "$profile_home/.bashrc")
fzf_bin=$(command -v fzf) || fail 'fzf is required for the options-path tests'
fzf_version=$(env -i HOME="$profile_home" "$fzf_bin" --version)
ln -s "$fzf_bin" "$fixture/bin/fzf"
profile_xdg="$fixture/Dev Config"
override="$profile_xdg/bash/fzfrc"
deployed="$profile_home/.config/bash/fzfrc"
mkdir -p "${override%/*}"
printf '%s\n' '--height=50%' >"$override"
assert_fzf_options "$override"
rm "$override"
assert_fzf_options "$deployed"
rm "$deployed"
assert_fzf_options unset
printf '[PASS] Bash fzf options-path tests completed.\n'
rm "$fixture/bin/fzf"
unset profile_xdg

shell_name=zsh
if shell_bin=$(command -v zsh); then
  shell_options=(-d)
  profile_home="$fixture/zsh home"
  copy_profiles "$profile_home" zsh
  printf '# Simulate a host without Homebrew initialization.\n' \
    >"$profile_home/.config/zsh/homebrew.zsh"
  printf '# Simulate a host without the optional vi-mode plugin.\n' \
    >"$profile_home/.config/zsh/conf.d/01-vi-mode.zsh"
  check_successful_conversions "$profile_home/sample file.txt"
  printf '[PASS] Zsh conversion tests completed.\n'

  run_profile "bindkey ' '; bindkey -M menuselect '^J'" || fail 'minimal startup failed'
  if grep -Eq 'command not found: zvm_|99-keybindings\.zsh source failed' "$fixture/stderr"; then
    fail 'minimal startup emitted a plugin binding error'
  fi
  printf '%s\n' '" " magic-space' '"^J" down-line-or-history' >"$fixture/expected"
  cmp -s "$fixture/expected" "$fixture/stdout" || fail 'native bindings did not load'
  printf '[PASS] Zsh startup without vi-mode completed.\n'

  local_modules="$profile_home/.config/zsh/conf.local.d"
  mkdir -p "$local_modules"
  printf 'print LATE=$options[null_glob]\n' >"$local_modules/90-second.zsh"
  printf 'print EARLY\nsetopt NULL_GLOB\n' >"$local_modules/10-first.zsh"
  printf 'return 1\n' >"$local_modules/50-error.zsh"
  printf 'setopt GLOB_DOTS\n' >"$profile_home/.config/zsh/conf.d/98-isolated.zsh"
  run_profile 'print -r -- "null_glob=$options[null_glob] glob_dots=$options[glob_dots]"' ||
    fail 'startup with local modules failed'
  printf '%s\n' EARLY LATE=on 'null_glob=on glob_dots=off' >"$fixture/expected"
  cmp -s "$fixture/expected" "$fixture/stdout" || fail 'local options did not persist in order'
  grep -Fq '50-error.zsh source failed' "$fixture/stderr" || fail 'missing local module warning'
  printf '[PASS] Zsh local module options completed.\n'
else
  printf '[SKIP] Zsh is unavailable.\n'
fi
