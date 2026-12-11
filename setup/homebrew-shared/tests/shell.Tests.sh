#!/usr/bin/env bash

# The child shell expands its own environment in the `-c` probes.
# shellcheck disable=SC2016
set -euo pipefail

repo=$(cd -- "${BASH_SOURCE[0]%/*}/../../.." && pwd -P)
fixture=$(mktemp -d "${TMPDIR:-/tmp}/shared brew shell.XXXXXX")
trap 'rm -rf -- "$fixture"' EXIT

shared="$fixture/etc/homebrew-shared"
prefix="$fixture/prefix"
personal="$fixture/personal"
system="$fixture/system"
home_dir="$fixture/home"
calls="$fixture/brew.calls"
mkdir -p "$prefix/bin" "$prefix/sbin" "$prefix/opt/llvm/bin" "$personal/bin" \
  "$system" "$home_dir/.config/bash/conf.d" "$home_dir/.config/zsh/conf.d"

relocate() {
  sed -e "s|/etc/homebrew-shared|$shared|g" \
    -e "s|/opt/homebrew|$prefix|g" \
    -e "s|/home/linuxbrew/\.linuxbrew|$prefix|g" "$1"
}

# Keep the actual entrypoints and base configuration in an isolated home.
cp "$repo/bash/.bash_profile" "$repo/bash/.bashrc" "$home_dir/"
cp "$repo/zsh/.zshenv" "$repo/zsh/.zprofile" "$repo/zsh/.zshrc" "$home_dir/"
for file in utils functions colors; do
  cp "$repo/bash/.config/bash/$file.bash" "$home_dir/.config/bash/"
  cp "$repo/zsh/.config/zsh/$file.zsh" "$home_dir/.config/zsh/"
done
cp "$repo/bash/.config/bash/env.bash" "$home_dir/.config/bash/"
cp "$repo/zsh/.config/zsh/plugins.zsh" "$home_dir/.config/zsh/"
cp "$repo/bash/.config/bash/conf.d/00-paths.bash" "$home_dir/.config/bash/conf.d/"
cp "$repo/bash/.config/bash/conf.d/01-mise.bash" "$home_dir/.config/bash/conf.d/"
cp "$repo/zsh/.config/zsh/conf.d/00-paths.zsh" "$home_dir/.config/zsh/conf.d/"
cp "$repo/zsh/.config/zsh/conf.d/01-mise.zsh" "$home_dir/.config/zsh/conf.d/"
for file in bash/homebrew.bash zsh/env.zsh zsh/homebrew.zsh; do
  relocate "$repo/${file%/*}/.config/$file" >"$home_dir/.config/$file"
done

make_tool() {
  printf '#!/bin/sh\nprintf "%%s\\n" "%s"\n' "$2" >"$1"
  chmod 755 "$1"
}

make_brew() {
  cat >"$1/bin/brew" <<'STUB'
#!/bin/sh
set -eu
prefix=${0%/bin/brew}
printf '%s\n' "$prefix" >>"$TEST_CALLS"
[ "$1" = shellenv ]
if [ "${TEST_FAIL_SHELLENV:-}" = 1 ]; then
  exit 19
fi
printf 'export HOMEBREW_PREFIX="%s" HOMEBREW_CELLAR="%s/Cellar" HOMEBREW_REPOSITORY="%s"\n' \
  "$prefix" "$prefix" "$prefix"
printf 'export PATH="%s/bin:%s/sbin:$PATH"\n' "$prefix" "$prefix"
STUB
  chmod 755 "$1/bin/brew"
}

make_tool "$system/cmake" system
make_tool "$personal/bin/cmake" personal
make_tool "$prefix/bin/cmake" shared
make_tool "$prefix/bin/ninja" ninja
make_tool "$prefix/bin/gcc-15" gcc
make_tool "$prefix/bin/g++-15" g++
make_tool "$prefix/opt/llvm/bin/clangd" clangd
make_brew "$personal"
make_brew "$prefix"

cat >"$fixture/assertions" <<'PROBE'
expect() {
  if [[ $1 != "$2" ]]; then
    printf 'Expected [%s], got [%s]\n' "$2" "$1" >&2
    exit 1
  fi
}
PROBE

cat >"$fixture/failed" <<'PROBE'
. "$TEST_FIXTURE/assertions"
case ":$PATH:" in
  *:"$TEST_PREFIX/"* | *:"$TEST_SHARED/tools/"*) echo 'Inherited incomplete PATH' >&2; exit 1 ;;
esac
expect "${HOMEBREW_PREFIX:-}" ''
expect "${HOMEBREW_CELLAR:-}" ''
expect "${HOMEBREW_REPOSITORY:-}" ''
expect "${HOMEBREW_BREW_FILE:-}" ''
expect "${HOMEBREW_SHARED_MODE:-}" ''
expect "$(cmake)" system
PROBE

cat >"$fixture/helper" <<'PROBE'
set -eu
. "$TEST_FIXTURE/assertions"
tools="$TEST_SHARED/tools"
unrelated="$TEST_SYSTEM::$TEST_FIXTURE/other:/usr/bin:/bin:"
export PATH="$TEST_PREFIX/bin:$TEST_SYSTEM:$TEST_PREFIX/sbin::$TEST_FIXTURE/other:/usr/bin:/bin:"
original=$PATH
. "$TEST_SHARED/env.sh"
expect "$PATH" "$original"
expect "${HOMEBREW_SHARED_MODE:-}" ''

brew-tools use cmake ninja missing clangd cmake 2>"$TEST_FIXTURE/warnings"
expect "$(cat "$TEST_FIXTURE/warnings")" 'brew-tools: unavailable command: missing'
expect "$PATH" "$tools/cmake:$tools/ninja:$tools/clangd:$unrelated"
expect "$(command -v cmake)" "$tools/cmake/cmake"
expect "$(cmake)" shared
expect "$(ninja)" ninja
expect "$(clangd)" clangd
expect "$(/bin/sh -c 'cmake')" shared
listing=$(brew-tools list)
for name in cmake ninja clangd; do
  [[ $listing == *"$name"$'\t'"$tools/$name/$name"$'\tselected'* ]]
done
for name in gcc-15 g++-15; do
  [[ $listing == *"$name"$'\t'"$tools/$name/$name"$'\tavailable'* ]]
done
brew-tools use cmake ninja clangd
expect "$PATH" "$tools/cmake:$tools/ninja:$tools/clangd:$unrelated"

# Simulate a login environment that inserts the shared bins and demotes a selected command.
child_path="$TEST_PREFIX/bin:$TEST_PREFIX/sbin:$TEST_SYSTEM:$tools/cmake:$tools/ninja:/usr/bin:/bin"
for flags in -lc -ic; do
  PATH=$child_path "$TEST_SHELL" "$flags" '
    . "$TEST_FIXTURE/assertions"
    expect "$(cmake)" shared
    expect "$(ninja)" ninja
    case ":$PATH:" in *:"$TEST_PREFIX/bin:"*) exit 1 ;; esac
  '
done
"$TEST_SHELL" -c '
  . "$TEST_FIXTURE/assertions"
  expect "$(cmake)" shared
'

cmake >"$TEST_FIXTURE/output"
expect "$(cat "$TEST_FIXTURE/output")" shared
brew-tools remove cmake
cmake >"$TEST_FIXTURE/output"
expect "$(cat "$TEST_FIXTURE/output")" system
expect "$PATH" "$tools/ninja:$tools/clangd:$unrelated"
brew-tools remove cmake
expect "$PATH" "$tools/ninja:$tools/clangd:$unrelated"

if TEST_FAIL_SHELLENV=1 brew-tools full; then
  exit 1
fi
expect "$PATH" "$tools/ninja:$tools/clangd:$unrelated"
expect "$HOMEBREW_SHARED_MODE" selected

brew-tools full
expect "$HOMEBREW_PREFIX" "$TEST_PREFIX"
expect "$PATH" "$TEST_PREFIX/bin:$TEST_PREFIX/sbin:$unrelated"
expect "$(cmake)" shared
full=$PATH
if brew-tools remove cmake 2>"$TEST_FIXTURE/warnings"; then
  exit 1
fi
expect "$(cat "$TEST_FIXTURE/warnings")" 'brew-tools: remove is available only in selected mode'
expect "$PATH" "$full"
expect "$HOMEBREW_SHARED_MODE" full
brew-tools full
expect "$PATH" "$full"
PATH="$TEST_SYSTEM:$PATH" "$TEST_SHELL" -ic '
  . "$TEST_FIXTURE/assertions"
  expect "$HOMEBREW_SHARED_MODE" full
  expect "$(cmake)" shared
'

brew-tools use clangd
expect "$(cmake)" system
expect "$(clangd)" clangd
expect "${HOMEBREW_PREFIX:-}" ''
expect "$PATH" "$tools/clangd:$unrelated"
PROBE

as_developer() {
  if ! env -i HOME="$home_dir" ZDOTDIR="$home_dir" SHELL="$shell_bin" TERM=dumb \
    PATH="$system:/usr/bin:/bin" TEST_SHELL="$shell_bin" TEST_FIXTURE="$fixture" \
    TEST_PREFIX="$prefix" TEST_PERSONAL="$personal" TEST_SYSTEM="$system" \
    TEST_SHARED="$shared" TEST_CALLS="$calls" "$@" >"$fixture/stdio" 2>&1; then
    cat "$fixture/stdio" >&2
    return 1
  fi
}

if (($# == 0)); then
  set -- "$(command -v bash)" "$(command -v zsh)"
fi

for shell_bin in "$@"; do
  # With no marker, the usual personal-prefix setup still runs.
  as_developer PATH="$prefix/bin:$system:/usr/bin:/bin" "$shell_bin" -lc '
    . "$TEST_FIXTURE/assertions"
    expect "$HOMEBREW_PREFIX" "$TEST_PREFIX"
  '
done

# Simulate the installer creating its marker and commands, then failing before publication.
for name in cmake ninja gcc-15 g++-15; do
  mkdir -p "$shared/tools/$name"
  ln -s "$prefix/bin/$name" "$shared/tools/$name/$name"
done
mkdir -p "$shared/tools/clangd"
ln -s "$prefix/opt/llvm/bin/clangd" "$shared/tools/clangd/clangd"
: >"$calls"

for shell_bin in "$@"; do
  as_developer PATH="$prefix/bin:$prefix/sbin:$shared/tools/cmake:$system:/usr/bin:/bin" \
    HOMEBREW_PREFIX="$prefix" HOMEBREW_CELLAR="$prefix/Cellar" HOMEBREW_REPOSITORY="$prefix" \
    HOMEBREW_BREW_FILE="$prefix/bin/brew" HOMEBREW_SHARED_MODE=full "$shell_bin" -lc '
    . "$TEST_FIXTURE/failed"
    PATH="$TEST_PREFIX/bin:$PATH" HOMEBREW_PREFIX="$TEST_PREFIX" "$TEST_SHELL" -ic '\''
      . "$TEST_FIXTURE/failed"
    '\''
  '
  as_developer "$shell_bin" -ic '. "$TEST_FIXTURE/failed"'
  if [[ ${shell_bin##*/} == zsh* ]]; then
    as_developer PATH="$prefix/bin:$system:/usr/bin:/bin" HOMEBREW_PREFIX="$prefix" \
      "$shell_bin" -c '. "$TEST_FIXTURE/failed"'
  fi
done
[[ ! -s $calls ]]

for shell_bin in "$@"; do
  as_developer PATH="$prefix/bin:$system:/usr/bin:/bin" HOMEBREW_PREFIX="$prefix" \
    HOMEBREW_BREW_FILE="$personal/bin/brew" "$shell_bin" -lc '
    . "$TEST_FIXTURE/assertions"
    expect "$HOMEBREW_PREFIX" "$TEST_PERSONAL"
    expect "$(cmake)" personal
    case ":$PATH:" in *:"$TEST_PREFIX/bin:"*) exit 1 ;; esac
  '
done

relocate "$repo/setup/homebrew-shared/env.sh" >"$shared/env.sh"
mkdir -p "$home_dir/.local/bin" "$home_dir/.local/share/mise/shims"
make_tool "$home_dir/.local/bin/cmake" home
make_tool "$home_dir/.local/share/mise/shims/cmake" shim
cat >"$home_dir/.local/bin/mise" <<'STUB'
#!/bin/sh
set -eu
[ "$1" = activate ] && [ "$3" = --shims ]
printf 'export PATH="$XDG_DATA_HOME/mise/shims:$PATH"\n'
STUB
chmod 755 "$home_dir/.local/bin/mise"

for shell_bin in "$@"; do
  if [[ ${shell_bin##*/} == zsh* ]]; then
    as_developer "$shell_bin" -fc '. "$TEST_FIXTURE/helper"'
  else
    as_developer "$shell_bin" --noprofile --norc -c '. "$TEST_FIXTURE/helper"'
  fi
  printf 'Shell fixtures passed in %s\n' "$shell_bin"
done
