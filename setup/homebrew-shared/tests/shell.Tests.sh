#!/usr/bin/env bash

# The child shell expands its own environment in the `-c` probes.
# shellcheck disable=SC2016
set -euo pipefail

repo=$(cd -- "${BASH_SOURCE[0]%/*}/../../.." && pwd -P)
fixture=$(mktemp -d "${TMPDIR:-/tmp}/shared brew shell.XXXXXX")
trap 'rm -rf -- "$fixture"' EXIT
fixture=$(cd -- "$fixture" && pwd -P)

prefix="$fixture/prefix"
shared="$prefix/etc/homebrew-shared"
personal="$fixture/personal"
system="$fixture/system"
home_dir="$fixture/home"
rust="$fixture/rust"
calls="$fixture/brew.calls"
mkdir -p "$prefix/bin" "$prefix/sbin" "$prefix/opt" "$personal/bin" "$personal/sbin" \
  "$personal/opt/llvm/bin" \
  "$prefix/share/zsh/site-functions" "$prefix/share/info" "$system" "$rust/bin" \
  "$rust/cargo/bin" "$home_dir/.config/bash/conf.d" "$home_dir/.config/zsh/conf.d"

relocate() {
  # Expand the fixture paths in the child shell, inside the module's path quotes.
  sed -e 's|/opt/homebrew|${TEST_PREFIX}|g' \
    -e 's|/home/linuxbrew/\.linuxbrew|${TEST_PREFIX}|g' \
    -e 's|/opt/rust|${TEST_RUST}|g' "$1"
}

# Keep the actual entrypoints and base configuration in an isolated home.
cp "$repo/bash/.bashrc" "$repo/zsh/.zshenv" "$repo/zsh/.zshrc" "$home_dir/"
# Model a system login profile that replaces PATH, using the fixture's system tools.
for file in bash/.bash_profile zsh/.zprofile; do
  {
    printf '%s\n' 'export PATH="$TEST_SYSTEM:/usr/bin:/bin"'
    cat "$repo/$file"
  } >"$home_dir/${file#*/}"
done
for file in functions colors wsl; do
  cp "$repo/bash/.config/bash/$file.bash" "$home_dir/.config/bash/"
  cp "$repo/zsh/.config/zsh/$file.zsh" "$home_dir/.config/zsh/"
done
cp "$repo/bash/.config/bash/utils.bash" "$home_dir/.config/bash/"
cp "$repo/zsh/.config/zsh/plugins.zsh" "$home_dir/.config/zsh/"
cp "$repo/bash/.config/bash/conf.d/00-paths.bash" "$home_dir/.config/bash/conf.d/"
cp "$repo/bash/.config/bash/conf.d/01-mise.bash" "$home_dir/.config/bash/conf.d/"
cp "$repo/zsh/.config/zsh/conf.d/00-paths.zsh" "$home_dir/.config/zsh/conf.d/"
cp "$repo/zsh/.config/zsh/conf.d/01-mise.zsh" "$home_dir/.config/zsh/conf.d/"
for file in bash/env.bash bash/homebrew.bash zsh/utils.zsh zsh/env.zsh zsh/homebrew.zsh; do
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
if [ "$1" = --prefix ]; then
  if [ "${TEST_FAIL_PREFIX:-}" = 1 ]; then
    printf 'fixture prefix query failed\n' >&2
    exit 18
  fi
  printf '%s\n' "$prefix"
  exit
fi
[ "$1" = shellenv ]
if [ "${TEST_FAIL_SHELLENV:-}" = 1 ]; then
  printf 'fixture shellenv failed\n' >&2
  exit 19
fi
printf 'export HOMEBREW_PREFIX="%s" HOMEBREW_CELLAR="%s/Cellar" HOMEBREW_REPOSITORY="%s"\n' \
  "$prefix" "$prefix" "$prefix"
printf 'export PATH="%s/bin:%s/sbin:$PATH"\n' "$prefix" "$prefix"
printf 'export INFOPATH="%s/share/info:${INFOPATH:-}"\n' "$prefix"
printf '%s\n' '[ -z "${MANPATH-}" ] || export MANPATH=":${MANPATH#:}"'
if [ "${2:-${SHELL##*/}}" = zsh ]; then
  printf 'fpath[1,0]="%s/share/zsh/site-functions"\nexport FPATH\n' "$prefix"
fi
STUB
  chmod 755 "$1/bin/brew"
}

make_tool "$system/cmake" system
make_tool "$system/clangd" system
make_tool "$personal/bin/cmake" personal
make_tool "$personal/opt/llvm/bin/clangd" personal-clangd
make_tool "$personal/opt/llvm/bin/llvm-probe" personal-llvm
for formula in cmake ninja gcc binutils llvm lld git curl; do
  mkdir -p "$prefix/Cellar/$formula/1/bin"
  ln -s "../Cellar/$formula/1" "$prefix/opt/$formula"
done
make_tool "$prefix/opt/cmake/bin/cmake" shared
make_tool "$prefix/opt/ninja/bin/ninja" ninja
make_tool "$prefix/opt/gcc/bin/gcc-15" gcc
make_tool "$prefix/opt/gcc/bin/g++-15" g++
make_tool "$prefix/opt/gcc/bin/gcc-9" gcc-old
make_tool "$prefix/opt/gcc/bin/g++-9" g++-old
make_tool "$prefix/opt/binutils/bin/as" brewed-as
make_tool "$prefix/opt/binutils/bin/ld" brewed-ld
make_tool "$prefix/opt/llvm/bin/clangd" clangd
make_tool "$prefix/opt/llvm/bin/clang" clang
make_tool "$prefix/opt/llvm/bin/clang++" clang++
make_tool "$prefix/opt/lld/bin/ld.lld" lld
make_tool "$prefix/opt/git/bin/git" brewed-git
make_tool "$prefix/opt/curl/bin/curl" brewed-curl
mkdir -p "$prefix/opt/git/sbin"
make_tool "$prefix/opt/git/sbin/fixture-admin-tool" brewed-admin
for pair in cmake:cmake ninja:ninja gcc:gcc-15 gcc:g++-15 git:git; do
  ln -s "../Cellar/${pair%:*}/1/bin/${pair#*:}" "$prefix/bin/${pair#*:}"
done
make_tool "$system/git" system-git
make_tool "$system/curl" system-curl
make_tool "$rust/bin/rustc" rust
make_tool "$rust/cargo/bin/cargo" cargo
ln -s "$prefix/opt/llvm/bin" "$fixture/llvm-bin"
# On Linux, exercise a keg-only curl with no link in the global Brew bin directory.
if [[ $OSTYPE == darwin* ]]; then
  ln -s "$prefix/opt/curl/bin/curl" "$prefix/bin/curl"
fi
ln -s "$prefix" "$fixture/brew-alias"
ln -s "$system" "$fixture/system-alias"
make_brew "$personal"
make_brew "$prefix"

mkdir -p "$fixture/aliases" "$fixture/wrappers/bin" "$fixture/etc/paths.d"
ln -s "$prefix/bin/brew" "$fixture/aliases/brew"
make_tool "$fixture/aliases/neighbor" neighbor
printf '%s\n' "$prefix/bin" >"$fixture/etc/paths.d/homebrew"
cat >"$fixture/wrappers/bin/brew" <<'STUB'
#!/bin/sh
exec "$TEST_PREFIX/bin/brew" "$@"
STUB
chmod 755 "$fixture/wrappers/bin/brew"

cat >"$fixture/assertions" <<'PROBE'
expect() {
  if [[ $1 != "$2" ]]; then
    printf 'Expected [%s], got [%s]\n' "$2" "$1" >&2
    exit 1
  fi
}

expect_contains() {
  case $1 in
    *"$2"*) ;;
    *)
      printf 'Expected [%s] to contain [%s]\n' "$1" "$2" >&2
      exit 1
      ;;
  esac
}

brew_git_curl_settings() {
  printf '%s\n' "${HOMEBREW_GIT_PATH-unset}" "${HOMEBREW_FORCE_BREWED_GIT-unset}" \
    "${HOMEBREW_CURL_PATH-unset}" "${HOMEBREW_FORCE_BREWED_CURL-unset}"
}

brew_state() {
  printf '%s\n' "$PATH" "${HOMEBREW_PREFIX-unset}" "${HOMEBREW_CELLAR-unset}" \
    "${HOMEBREW_REPOSITORY-unset}" "${HOMEBREW_BREW_FILE-unset}" \
    "${HOMEBREW_PERSONAL_BREW_FILE-unset}" \
    "${HOMEBREW_PERSONAL_ACTIVE-unset}" "${HOMEBREW_PERSONAL_PATHS-unset}" \
    "${HOMEBREW_SHARED_MODE-unset}" "${HOMEBREW_SHARED_FORMULAE-unset}" \
    "${HOMEBREW_SHARED_TOOLCHAIN-unset}" "${CC-unset}" "${CXX-unset}" "${LDFLAGS-unset}" \
    "${INFOPATH-unset}" "${FPATH-unset}" "${MANPATH-unset}"
  brew_git_curl_settings
}

expect_caller_git_curl_settings() {
  expect "${HOMEBREW_GIT_PATH-unset}" "$TEST_PREFIX/opt/git/bin/git"
  expect "${HOMEBREW_FORCE_BREWED_GIT-unset}" 0
  expect "${HOMEBREW_CURL_PATH-unset}" "$TEST_PREFIX/opt/curl/bin/curl"
  expect "${HOMEBREW_FORCE_BREWED_CURL-unset}" ''
}

expect_failure() {
  local expected_status=$1 expected_message=$2 before actual_status diagnostic
  shift 2
  before=$(brew_state)
  if "$@" >|"$TEST_FIXTURE/failure.stdout" 2>|"$TEST_FIXTURE/failure.stderr"; then
    printf 'Expected %s to fail\n' "$*" >&2
    exit 1
  else
    actual_status=$?
  fi
  if [[ $actual_status != "$expected_status" ]]; then
    printf 'Failed command: %s\n' "$*" >&2
    cat "$TEST_FIXTURE/failure.stderr" >&2
  fi
  expect "$actual_status" "$expected_status"
  expect "$(cat "$TEST_FIXTURE/failure.stdout")" ''
  diagnostic=$(cat "$TEST_FIXTURE/failure.stderr")
  expect_contains "$diagnostic" "$expected_message"
  case $diagnostic in
    *"$expected_message"*"$expected_message"*)
      printf 'Repeated %s diagnostic: %s\n' "$1" "$diagnostic" >&2
      exit 1
      ;;
  esac
  expect "$(brew_state)" "$before"
}

expect_neutral() {
  case ":$PATH:" in
    *:"$TEST_PREFIX/"* | \
    *:"$TEST_FIXTURE/brew-alias/bin:"* | *:"$TEST_FIXTURE/llvm-bin:"* | \
    *:"$TEST_FIXTURE/cmake-alias:"*)
      printf 'Shared directories in neutral PATH: %s\n' "$PATH" >&2
      exit 1
      ;;
  esac
  expect "${HOMEBREW_PREFIX:-}" ''
  expect "${HOMEBREW_CELLAR:-}" ''
  expect "${HOMEBREW_REPOSITORY:-}" ''
  expect "${HOMEBREW_SHARED_MODE:-}" ''
  expect "${HOMEBREW_SHARED_FORMULAE:-}" ''
  expect "${HOMEBREW_SHARED_TOOLCHAIN:-}" ''
  expect "${HOMEBREW_PERSONAL_ACTIVE:-}" ''
  expect "${HOMEBREW_PERSONAL_PATHS:-}" ''
  expect "$(clangd)" system
  expect "$(git)" system-git
  expect "$(curl)" system-curl
}

expect_full() {
  expect "$HOMEBREW_SHARED_MODE" full
  expect "$HOMEBREW_PREFIX" "$TEST_PREFIX"
  expect "$HOMEBREW_BREW_FILE" "$TEST_PREFIX/bin/brew"
  expect "$(cmake)" shared
  expect "$(git)" brewed-git
  if [[ $OSTYPE == linux* ]]; then
    expect "$(curl)" system-curl
  else
    expect "$(curl)" brewed-curl
  fi
}

expect_personal_commands() {
  expect "cmake $(cmake)" "cmake $1"
  expect "clangd $(clangd)" "clangd $2"
  expect "$(llvm-probe)" personal-llvm
  if [[ $1 == system && :$PATH: == *:"$TEST_PERSONAL/sbin":* ]]; then
    printf 'Personal sbin in formula-only PATH: %s\n' "$PATH" >&2
    exit 1
  fi
}

expect_personal_inheritance() {
  local flags
  expect_personal_commands "$@"
  for flags in -lc -ic -lic -c; do
    "$TEST_SHELL" "$flags" '
      . "$TEST_FIXTURE/assertions"
      expect_personal_commands "$@"
    ' personal-child "$@" || exit
  done
}
PROBE

cat >"$fixture/helper" <<'PROBE'
set -eu
. "$TEST_FIXTURE/assertions"
opt="$TEST_PREFIX/opt"
unrelated="$TEST_SYSTEM::$TEST_FIXTURE/other:/usr/bin:/bin:"
export PATH="$TEST_PREFIX/bin:$TEST_FIXTURE/cmake-alias:$unrelated"
original=$PATH
. "$TEST_SHARED/env.sh"
expect "$PATH" "$original"
expect "${HOMEBREW_SHARED_MODE:-}" ''

expect_failure 2 'Usage: homebrew-shared-tool-list' homebrew-shared-tool-list extra
expect_failure 2 'Usage: homebrew-shared-path-prepend' homebrew-shared-path-prepend extra
expect_failure 2 'Usage: homebrew-shared-path-remove' homebrew-shared-path-remove extra
expect_failure 2 'Usage: homebrew-shared-tool-path-prepend FORMULA...' \
  homebrew-shared-tool-path-prepend
expect_failure 2 'Usage: homebrew-shared-tool-path-remove FORMULA' \
  homebrew-shared-tool-path-remove
expect_failure 2 'Usage: homebrew-shared-tool-path-remove FORMULA' \
  homebrew-shared-tool-path-remove ../cmake
expect_failure 2 'Usage: homebrew-shared-toolchain gcc|llvm' homebrew-shared-toolchain invalid
expect_failure 2 'Usage: homebrew-shared-run gcc|llvm -- COMMAND [ARG...]' homebrew-shared-run gcc
expect_failure 2 'Usage: homebrew-shared-run gcc|llvm -- COMMAND [ARG...]' \
  homebrew-shared-run gcc /bin/true
OSTYPE=unsupported-probe expect_failure 1 'available on Linux and Apple Silicon macOS' \
  homebrew-shared-path-prepend
unknown="homebrew-shared-tool-path-prepend: Unknown shared formula 'missing'."
unknown="$unknown Run \`homebrew-shared-tool-list\` to see available names."
expect_failure 1 "$unknown" homebrew-shared-tool-path-prepend cmake ninja missing llvm
homebrew-shared-tool-path-prepend cmake ninja llvm cmake
expect "$PATH" "$opt/cmake/bin:$opt/ninja/bin:$opt/llvm/bin:$unrelated"
expect "$(command -v cmake)" "$opt/cmake/bin/cmake"
expect "$(cmake)" shared
expect "$(ninja)" ninja
expect "$(clangd)" clangd
expect "$(/bin/sh -c 'cmake')" shared
expect "$HOMEBREW_SHARED_MODE" selected
expect "$HOMEBREW_SHARED_FORMULAE" cmake:ninja:llvm
unknown="homebrew-shared-tool-path-remove: Unknown shared formula 'missing'."
unknown="$unknown Run \`homebrew-shared-tool-list\` to see available names."
expect_failure 1 "$unknown" homebrew-shared-tool-path-remove missing
listing=$(homebrew-shared-tool-list)
for name in cmake ninja llvm; do
  [[ $listing == *"$name"$'\t'"$opt/$name"$'\tselected'* ]]
done
for name in gcc curl; do
  [[ $listing == *"$name"$'\t'"$opt/$name"$'\tavailable'* ]]
done
homebrew-shared-tool-path-prepend cmake ninja llvm
expect "$PATH" "$opt/cmake/bin:$opt/ninja/bin:$opt/llvm/bin:$unrelated"

# Simulate a login environment that inserts the shared bins and demotes a selected command.
child_path="$TEST_PREFIX/bin:$TEST_PREFIX/sbin:$TEST_SYSTEM:$opt/cmake/bin:$opt/ninja/bin:/usr/bin:/bin"
child_path="$TEST_FIXTURE/brew-alias/bin:$child_path"
for flags in -lc -ic; do
  PATH=$child_path "$TEST_SHELL" "$flags" '
    . "$TEST_FIXTURE/assertions"
    expect "$HOMEBREW_SHARED_FORMULAE" cmake:ninja:llvm
    expect "$(cmake)" shared
    expect "$(ninja)" ninja
    expect "$(command -v clangd)" "$TEST_PREFIX/opt/llvm/bin/clangd"
    case ":$PATH:" in *:"$TEST_PREFIX/bin:"* | *:"$TEST_FIXTURE/brew-alias/bin:"*) exit 1 ;; esac
  '
done
"$TEST_SHELL" -c '
  . "$TEST_FIXTURE/assertions"
  expect "$(cmake)" shared
  expect "$(ninja)" ninja
  expect "$(clangd)" clangd
'

cmake >/dev/null
homebrew-shared-tool-path-remove cmake
expect "$(cmake)" system
expect "$PATH" "$opt/ninja/bin:$opt/llvm/bin:$unrelated"
"$TEST_SHELL" -lc '
  . "$TEST_FIXTURE/assertions"
  expect "$(command -v ninja)" "$TEST_PREFIX/opt/ninja/bin/ninja"
  case "$(command -v cmake)" in "$TEST_PREFIX/"*) exit 1 ;; esac
'
homebrew-shared-tool-path-remove cmake
expect "$PATH" "$opt/ninja/bin:$opt/llvm/bin:$unrelated"

TEST_FAIL_SHELLENV=1 expect_failure 19 'fixture shellenv failed' homebrew-shared-path-prepend
expect_contains "$(cat "$TEST_FIXTURE/failure.stderr")" 'Ask the administrator'
export INFOPATH="$TEST_FIXTURE/info:/usr/share/info:"
export MANPATH="$TEST_FIXTURE/man:/usr/share/man"
if [[ -n ${ZSH_VERSION:-} ]]; then
  export FPATH="$TEST_FIXTURE/completions:$FPATH"
fi
original_info=$INFOPATH
original_fpath=${FPATH:-}
original_man=$MANPATH
homebrew-shared-path-prepend
expected_unset=$(printf '%s\n' unset unset unset unset)
expect "$(brew_git_curl_settings)" "$expected_unset"
expect_full
listing=$(homebrew-shared-tool-list)
expect_contains "$listing" "cmake"$'\t'"$opt/cmake"$'\tfull'
expect_contains "$listing" "llvm"$'\t'"$opt/llvm"$'\tavailable'
expect "$INFOPATH" "$TEST_PREFIX/share/info:$original_info"
expect "$MANPATH" ":$original_man"
if [[ -n ${ZSH_VERSION:-} ]]; then
  expect "$FPATH" "$TEST_PREFIX/share/zsh/site-functions:$original_fpath"
fi
expect "${HOMEBREW_SHARED_FORMULAE:-}" ''
full=$PATH
expect_failure 1 'Run `homebrew-shared-path-remove`' homebrew-shared-tool-path-remove cmake
expect_failure 1 'Unknown shared formula' homebrew-shared-tool-path-prepend llvm missing
homebrew-shared-path-prepend
expect "$PATH" "$full"
for flags in -lc -ic -c; do
  child_path=$PATH
  [[ $flags == -c ]] || child_path="$TEST_SYSTEM:$PATH"
  PATH=$child_path "$TEST_SHELL" "$flags" '
    . "$TEST_FIXTURE/assertions"
    expect_full
    expect "$(brew_git_curl_settings)" "$1"
  ' full-child "$expected_unset"
done

if [[ $OSTYPE == linux* ]]; then
  # Developer activation uses linked tools even when keg-only curl is absent.
  brewed_curl="$TEST_PREFIX/opt/curl/bin/curl"
  mv "$brewed_curl" "$brewed_curl.saved"
  "$TEST_SHELL" -ic '
    . "$TEST_FIXTURE/assertions"
    expect_full
    homebrew-shared-path-remove
    homebrew-shared-path-prepend
    expect_full
  '
  mv "$brewed_curl.saved" "$brewed_curl"
fi

export HOMEBREW_GIT_PATH="$TEST_PREFIX/opt/git/bin/git" HOMEBREW_FORCE_BREWED_GIT=0
export HOMEBREW_CURL_PATH="$TEST_PREFIX/opt/curl/bin/curl" HOMEBREW_FORCE_BREWED_CURL=''
homebrew-shared-path-prepend
expect_caller_git_curl_settings
"$TEST_SHELL" -ic '
  . "$TEST_FIXTURE/assertions"
  expect_full
  expect_caller_git_curl_settings
'

export PATH="$TEST_FIXTURE/llvm-bin:$TEST_PREFIX/opt/llvm/bin:$PATH"
expect "$(command -v clangd)" "$TEST_FIXTURE/llvm-bin/clangd"
homebrew-shared-tool-path-prepend llvm ninja
expect "$(clangd)" clangd
expect "${HOMEBREW_PREFIX:-}" ''
expect "$PATH" "$opt/llvm/bin:$opt/ninja/bin:$unrelated"
expect "$INFOPATH" "$original_info"
expect "${FPATH:-}" "$original_fpath"
expect "$MANPATH" "$original_man"
expect_caller_git_curl_settings
homebrew-shared-tool-path-remove ninja
homebrew-shared-tool-path-remove llvm
expect "$PATH" "$unrelated"
expect_neutral
expect_caller_git_curl_settings

homebrew-shared-path-prepend
expect_caller_git_curl_settings
homebrew-shared-path-remove
expect "$PATH" "$unrelated"
expect "$INFOPATH" "$original_info"
expect "${FPATH:-}" "$original_fpath"
expect_neutral
expect_caller_git_curl_settings

# Formula selection includes its executable directories without enabling the prefix.
homebrew-shared-tool-path-prepend git curl
expect "$PATH" "$opt/git/bin:$opt/git/sbin:$opt/curl/bin:$unrelated"
expect "$(git)" brewed-git
expect "$(curl)" brewed-curl
expect "$(fixture-admin-tool)" brewed-admin
homebrew-shared-path-remove
expect "$PATH" "$unrelated"

# Toolchain selection is inherited and can coexist with explicitly selected formulae.
export CC='' LDFLAGS='caller flags'
unset CXX
homebrew-shared-tool-path-prepend cmake
homebrew-shared-toolchain gcc
expect "$HOMEBREW_SHARED_MODE" selected
expect "$HOMEBREW_SHARED_TOOLCHAIN" gcc
expect "$HOMEBREW_SHARED_FORMULAE" cmake
expect "$CC" "$opt/gcc/bin/gcc-15"
expect "$CXX" "$opt/gcc/bin/g++-15"
expect "$LDFLAGS" 'caller flags'
gcc_path="$opt/gcc/bin"
llvm_path="$opt/llvm/bin"
if [[ $OSTYPE == linux* ]]; then
  gcc_path="$gcc_path:$opt/binutils/bin"
  llvm_path="$llvm_path:$opt/lld/bin"
  expect "$(ld)" brewed-ld
  expect "$(as)" brewed-as
fi
expect "$PATH" "$gcc_path:$opt/cmake/bin:$unrelated"
# Linux profiles require the companion tools. Apple compilers use the platform linker.
(
  mv "$opt/binutils/bin/as" "$opt/binutils/bin/as.saved"
  mv "$opt/lld/bin/ld.lld" "$opt/lld/bin/ld.lld.saved"
  trap 'mv "$opt/binutils/bin/as.saved" "$opt/binutils/bin/as"
        mv "$opt/lld/bin/ld.lld.saved" "$opt/lld/bin/ld.lld"' EXIT
  OSTYPE=linux-gnu
  expect_failure 1 "$opt/binutils/bin/as" homebrew-shared-toolchain gcc
  expect_failure 1 "$opt/lld/bin/ld.lld" homebrew-shared-run llvm -- /bin/true
  OSTYPE=darwin
  homebrew-shared-toolchain llvm
  expect "$PATH" "$opt/llvm/bin:$opt/cmake/bin:$unrelated"
  homebrew-shared-toolchain gcc
  expect "$PATH" "$opt/gcc/bin:$opt/cmake/bin:$unrelated"
)
for flags in -lc -ic -c; do
  "$TEST_SHELL" "$flags" '
    . "$TEST_FIXTURE/assertions"
    expect "$HOMEBREW_SHARED_TOOLCHAIN" gcc
    expect "$HOMEBREW_SHARED_FORMULAE" cmake
    expect "$CC" "$TEST_PREFIX/opt/gcc/bin/gcc-15"
    expect "$CXX" "$TEST_PREFIX/opt/gcc/bin/g++-15"
    expect "$(cmake)" shared
    . "$TEST_SHARED/env.sh"
    homebrew-shared-path-remove
    expect "${CC-unset}" ""
    expect "${CXX-unset}" unset
  '
done

# In a child shell, discard a missing formula and toolchain without losing healthy choices.
(
  homebrew-shared-tool-path-prepend ninja
  mv "$opt/ninja/bin" "$opt/ninja/bin.saved"
  mv "$opt/gcc/bin" "$opt/gcc/bin.saved"
  trap 'mv "$opt/gcc/bin.saved" "$opt/gcc/bin"; mv "$opt/ninja/bin.saved" "$opt/ninja/bin"' EXIT
  expect_failure 1 'toolchain' homebrew-shared-toolchain gcc
  "$TEST_SHELL" -ic '
    . "$TEST_FIXTURE/assertions"
    expect "${HOMEBREW_SHARED_TOOLCHAIN:-}" ""
    expect "$HOMEBREW_SHARED_FORMULAE" cmake
    expect "$(cmake)" shared
    expect "${CC-unset}" ""
    expect "${CXX-unset}" unset
    case ":$PATH:" in
      *:"$TEST_PREFIX/opt/gcc/bin":* | *:"$TEST_PREFIX/opt/binutils/bin":* | \
      *:"$TEST_PREFIX/opt/ninja/bin":*) exit 1 ;;
    esac
  '
)

# Run can replace the toolchain for one command and forwards its arguments and status.
before=$(brew_state)
homebrew-shared-run llvm -- /bin/sh -eu -c '
  test "$#" -eq 2
  test "$1" = "argument with spaces"
  test "$2" = "--"
  test "$CC" = "$TEST_PREFIX/opt/llvm/bin/clang"
  test "$CXX" = "$TEST_PREFIX/opt/llvm/bin/clang++"
  test "$(cmake)" = shared
' probe 'argument with spaces' --
expect "$(brew_state)" "$before"
expect_failure 23 'fixture command failed' homebrew-shared-run llvm -- /bin/sh -c \
  'echo "fixture command failed" >&2; exit 23'
homebrew-shared-toolchain llvm
expect "$PATH" "$llvm_path:$opt/cmake/bin:$unrelated"
expect "$CC" "$opt/llvm/bin/clang"
expect "$CXX" "$opt/llvm/bin/clang++"
expect "$LDFLAGS" 'caller flags'
if [[ $OSTYPE == linux* ]]; then
  expect "$(ld.lld)" lld
fi
homebrew-shared-path-prepend
expect_full
expect "${CC-unset}" ''
expect "${CXX-unset}" unset
before=$(brew_state)
homebrew-shared-run gcc -- /bin/sh -eu -c '
  test "$HOMEBREW_SHARED_MODE" = selected
  test "$CC" = "$TEST_PREFIX/opt/gcc/bin/gcc-15"
'
expect "$(brew_state)" "$before"
homebrew-shared-toolchain gcc
homebrew-shared-path-remove
expect_neutral
expect "$PATH" "$unrelated"
expect "${CC-unset}" ''
expect "${CXX-unset}" unset
expect "$LDFLAGS" 'caller flags'

# A shell-local compiler setting must not become part of a child process's environment.
(
  unset CC CXX
  CC='local compiler'
  CXX='local compiler++'
  export MANPATH=''
  homebrew-shared-toolchain gcc
  homebrew-shared-toolchain llvm
  homebrew-shared-path-remove
  expect "$CC" 'local compiler'
  expect "$CXX" 'local compiler++'
  expect "${MANPATH-unset}" ''
  /bin/sh -c 'test -z "${CC+x}${CXX+x}"'
)

if [[ -n ${BASH_VERSION:-} ]]; then
  # With hashing disabled, successful activation must still return success.
  (
    set +h
    homebrew-shared-tool-path-prepend git
    expect "$(git)" brewed-git
    homebrew-shared-path-prepend
    expect_full
    homebrew-shared-path-remove
    expect_neutral
  )
fi
PROBE

as_developer() {
  if ! env -i HOME="$home_dir" ZDOTDIR="$home_dir" SHELL="$shell_bin" TERM=dumb \
    PATH="$system:/usr/bin:/bin" TEST_SHELL="$shell_bin" TEST_FIXTURE="$fixture" \
    TEST_PREFIX="$prefix" TEST_PERSONAL="$personal" TEST_SYSTEM="$system" TEST_RUST="$rust" \
    TEST_SHARED="$shared" TEST_CALLS="$calls" "$@" >"$fixture/stdout" 2>"$fixture/stderr"; then
    cat "$fixture/stdout" "$fixture/stderr" >&2
    return 1
  fi
}

quiet_startup() {
  as_developer "$@" || return
  # Interactive shells can emit unrelated job control and optional-tool diagnostics in CI.
  if grep -iE 'homebrew|brew init|brew shellenv' "$fixture/stderr" >&2; then
    return 1
  fi
}

if (($# == 0)); then
  set -- "$(command -v bash)" "$(command -v zsh)"
fi

for shell_bin in "$@"; do
  # With no marker, the usual personal-prefix setup still runs.
  quiet_startup PATH="$prefix/bin:$system:/usr/bin:/bin" "$shell_bin" -lc '
    . "$TEST_FIXTURE/assertions"
    expect "$HOMEBREW_PREFIX" "$TEST_PREFIX"
    expect "$(cmake)" shared
  '
done

# Simulate the installer creating its marker, then failing before publication.
mkdir -p "$shared"
ln -s "$prefix/opt/cmake/bin" "$fixture/cmake-alias"
: >"$calls"

# Include a symlinked ancestor and a symlink to a formula's bin directory.
aliased_path="$fixture/brew-alias/bin:$fixture/llvm-bin:$fixture/cmake-alias"
aliased_path="$aliased_path:$fixture/system-alias:/usr/bin:/bin"
for shell_bin in "$@"; do
  quiet_startup PATH="$prefix/bin:$prefix/sbin:$prefix/opt/cmake/bin:$system:/usr/bin:/bin" \
    HOMEBREW_PREFIX="$prefix" HOMEBREW_CELLAR="$prefix/Cellar" HOMEBREW_REPOSITORY="$prefix" \
    HOMEBREW_BREW_FILE="$prefix/bin/brew" HOMEBREW_SHARED_MODE=full \
    HOMEBREW_GIT_PATH="$prefix/opt/git/bin/git" HOMEBREW_FORCE_BREWED_GIT=0 \
    HOMEBREW_CURL_PATH="$prefix/opt/curl/bin/curl" HOMEBREW_FORCE_BREWED_CURL= \
    MANPATH=":$fixture/man" HOMEBREW_SHARED_SAVED_MANPATH="$fixture/man" \
    INFOPATH="$prefix/share/info:$fixture/info:" \
    FPATH="$prefix/share/zsh/site-functions:$fixture/completions" "$shell_bin" -lc '
    . "$TEST_FIXTURE/assertions"
    expect_neutral
    expect_caller_git_curl_settings
    expect "${HOMEBREW_BREW_FILE:-}" ""
    expect "$INFOPATH" "$TEST_FIXTURE/info:"
    expect "$FPATH" "$TEST_FIXTURE/completions"
    expect "$MANPATH" "$TEST_FIXTURE/man"
    expect "${HOMEBREW_SHARED_SAVED_MANPATH-unset}" unset
    expect "$(cmake)" system
    PATH="$TEST_PREFIX/bin:$PATH" HOMEBREW_PREFIX="$TEST_PREFIX" "$TEST_SHELL" -ic '\''
      . "$TEST_FIXTURE/assertions"
      expect_neutral
      expect_caller_git_curl_settings
    '\''
  '
  quiet_startup PATH="$aliased_path" "$shell_bin" -ic '
    . "$TEST_FIXTURE/assertions"
    expect_neutral
    expect "$(cmake)" system
  '
  quiet_startup PATH="$prefix/opt/gcc/bin:$system:/usr/bin:/bin" \
    HOMEBREW_SHARED_MODE=selected HOMEBREW_SHARED_TOOLCHAIN=gcc HOMEBREW_SHARED_SAVED_CC= \
    CC="$prefix/opt/gcc/bin/gcc-15" CXX="$prefix/opt/gcc/bin/g++-15" "$shell_bin" -ic '
    . "$TEST_FIXTURE/assertions"
    expect_neutral
    expect "${CC-unset}" ""
    expect "${CXX-unset}" unset
  '
  if [[ ${shell_bin##*/} == zsh* ]]; then
    quiet_startup PATH="$aliased_path" HOMEBREW_PREFIX="$prefix" "$shell_bin" -c '
      . "$TEST_FIXTURE/assertions"
      expect_neutral
    '
  fi
  as_developer "$shell_bin" -lc '
    . "$TEST_FIXTURE/assertions"
    recovery="Ask the administrator to run \`sudo ./setup/homebrew-shared/manage.sh apply\`"
    expect_failure 1 "$recovery" homebrew-shared-path-prepend
    expect_failure 1 "$recovery" homebrew-shared-tool-path-prepend cmake
    expect_failure 1 "$recovery" homebrew-shared-tool-list
    expect_failure 1 "$recovery" homebrew-shared-toolchain gcc
    expect_failure 1 "$recovery" homebrew-shared-run llvm -- /bin/true
    sudo() { return 23; }
    expect_failure 1 "$recovery" owner_brew update
  '
done
[[ ! -s $calls ]]

# Publishing the shared environment makes the same requests usable.
relocate "$repo/setup/homebrew-shared/env.sh" >"$shared/env.sh"
for shell_bin in "$@"; do
  quiet_startup PATH="$fixture/aliases:$personal/bin:$system:/usr/bin:/bin" "$shell_bin" -ic '
    . "$TEST_FIXTURE/assertions"
    expect_neutral
    sudo() {
      expect "$1" -u
      expect "$2" "$expected_owner"
      expect "$5" "HOME=$expected_home"
      printf "fixture sudo denied access\n" >&2
      return 23
    }
    expected_owner=linuxbrew expected_home=/home/linuxbrew OSTYPE=linux-gnu \
      expect_failure 23 "fixture sudo denied access" owner_brew update
    expected_owner=macbrew expected_home=/Users/macbrew OSTYPE=darwin \
      expect_failure 23 "fixture sudo denied access" owner_brew update
  '
  quiet_startup PATH="$aliased_path" "$shell_bin" -lc '
    . "$TEST_FIXTURE/assertions"
    expect_neutral
  '
done
[[ ! -s $calls ]]

# Exercise the precedence of a formula-specific command over its linked counterpart.
make_tool "$personal/bin/clangd" personal-linked-clangd
for shell_bin in "$@"; do
  quiet_startup HOMEBREW_PREFIX="$prefix" "$shell_bin" -lc '
    . "$TEST_FIXTURE/assertions"
    expect_neutral
    expect "${HOMEBREW_BREW_FILE:-}" ""
  '
  quiet_startup HOMEBREW_BREW_FILE="$fixture/aliases/brew" "$shell_bin" -ic '
    . "$TEST_FIXTURE/assertions"
    expect_neutral
    expect "${HOMEBREW_BREW_FILE:-}" ""
  '
  # Capture the configuration without querying a wrapper on startup.
  quiet_startup HOMEBREW_PREFIX="$fixture/wrappers" "$shell_bin" -lc '
    . "$TEST_FIXTURE/assertions"
    expect_neutral
    expect "$(cmake)" system
    expect "$HOMEBREW_BREW_FILE" "$TEST_FIXTURE/wrappers/bin/brew"
  '
  quiet_startup HOMEBREW_BREW_FILE="$fixture/wrappers/bin/brew" "$shell_bin" -lic '
    . "$TEST_FIXTURE/assertions"
    expect_neutral
    expect "$(cmake)" system
    expect_failure 1 "Set HOMEBREW_BREW_FILE to a personal Brew executable." homebrew-path-prepend
    expect_neutral
    export HOMEBREW_BREW_FILE="$TEST_PERSONAL/bin/brew"
    homebrew-path-prepend
    expect "$(cmake)" personal
  '
  as_developer "$shell_bin" -lc '
    . "$TEST_FIXTURE/assertions"
    recovery="Set HOMEBREW_BREW_FILE to a personal Brew executable."
    expect_failure 2 "Usage: homebrew-path-prepend" homebrew-path-prepend extra
    expect_failure 2 "Usage: homebrew-path-remove" homebrew-path-remove extra
    expect_failure 2 "Usage: homebrew-tool-path-prepend FORMULA..." homebrew-tool-path-prepend
    expect_failure 2 "Usage: homebrew-tool-path-prepend FORMULA..." \
      homebrew-tool-path-prepend ../llvm
    expect_failure 127 HOMEBREW_BREW_FILE homebrew-path-prepend
    HOMEBREW_BREW_FILE="$TEST_FIXTURE/missing/brew" \
      expect_failure 127 "Set HOMEBREW_BREW_FILE to an executable personal Brew" \
      homebrew-path-prepend
    HOMEBREW_BREW_FILE="$TEST_FIXTURE/aliases/brew" \
      expect_failure 1 "$recovery" homebrew-path-prepend
    symlink_error=$(cat "$TEST_FIXTURE/failure.stderr")
    expect_contains "$symlink_error" "$TEST_FIXTURE/aliases/brew"
    expect_contains "$symlink_error" "$TEST_PREFIX/bin/brew"
    HOMEBREW_PREFIX="$TEST_FIXTURE/wrappers" \
      expect_failure 1 "$recovery" homebrew-path-prepend
    wrapper_error=$(cat "$TEST_FIXTURE/failure.stderr")
    expect_contains "$wrapper_error" "$TEST_FIXTURE/wrappers/bin/brew"
    expect_contains "$wrapper_error" "$TEST_PREFIX"
    expect_neutral
    export HOMEBREW_BREW_FILE="$TEST_PERSONAL/bin/brew"
    TEST_FAIL_PREFIX=1 expect_failure 18 "fixture prefix query failed" homebrew-path-prepend
    expect_contains "$(cat "$TEST_FIXTURE/failure.stderr")" "Check HOMEBREW_BREW_FILE"
    TEST_FAIL_SHELLENV=1 expect_failure 19 "fixture shellenv failed" homebrew-path-prepend
    expect_contains "$(cat "$TEST_FIXTURE/failure.stderr")" "Check HOMEBREW_BREW_FILE"
    homebrew-path-prepend
    expect "$HOMEBREW_PREFIX" "$TEST_PERSONAL"
    expect "$(cmake)" personal
    expect_failure 1 "Check \`brew list\`" homebrew-tool-path-prepend llvm missing
    homebrew-tool-path-prepend llvm
    expect "$(clangd)" personal-clangd
    expect_failure 1 "Run \`homebrew-path-remove\`" homebrew-shared-path-prepend
    expect_failure 1 "Run \`homebrew-path-remove\`" homebrew-shared-tool-path-prepend cmake
    expect_failure 1 "Run \`homebrew-path-remove\`" homebrew-shared-toolchain gcc
    homebrew-path-remove
    expect "$(cmake)" system
    homebrew-shared-path-prepend
    expect "$(cmake)" shared
    expect "$HOMEBREW_BREW_FILE" "$TEST_PREFIX/bin/brew"
    conflict="homebrew-path-prepend: Shared Homebrew is active."
    conflict="$conflict Run \`homebrew-shared-path-remove\` first."
    expect_failure 1 "$conflict" homebrew-path-prepend
    homebrew-shared-path-remove
    expect_neutral
    expect "$HOMEBREW_BREW_FILE" "$TEST_PERSONAL/bin/brew"
    "$TEST_SHELL" -lc '\''
      . "$TEST_FIXTURE/assertions"
      expect_neutral
      expect "$HOMEBREW_BREW_FILE" "$TEST_PERSONAL/bin/brew"
      expect "$(cmake)" system
    '\''
    homebrew-shared-tool-list >/dev/null
    homebrew-shared-tool-path-prepend cmake
    expect "$(command -v cmake)" "$TEST_PREFIX/opt/cmake/bin/cmake"
    expect "${HOMEBREW_BREW_FILE:-}" ""
    expect_failure 1 "Run \`homebrew-shared-path-remove\`" homebrew-path-prepend
    homebrew-shared-tool-path-remove cmake
    "$TEST_SHELL" -lc '\''
      . "$TEST_FIXTURE/assertions"
      expect_neutral
      expect "$HOMEBREW_BREW_FILE" "$TEST_PERSONAL/bin/brew"
      expect "$(cmake)" system
    '\''
    homebrew-path-prepend
    expect "$(cmake)" personal
  '
  quiet_startup HOMEBREW_BREW_FILE="$personal/bin/brew" "$shell_bin" -lc '
    . "$TEST_FIXTURE/assertions"
    expect_neutral
    expect "$HOMEBREW_BREW_FILE" "$TEST_PERSONAL/bin/brew"
    expect "$(cmake)" system
    homebrew-tool-path-prepend llvm
    expect_personal_inheritance system personal-clangd
    formula_bin="$TEST_PERSONAL/opt/llvm/bin"
    mv "$formula_bin" "$formula_bin.saved" || exit
    ln -s "$TEST_PREFIX/opt/llvm/bin" "$formula_bin" || exit
    "$TEST_SHELL" -ic '\''
      . "$TEST_FIXTURE/assertions"
      expect_neutral
    '\'' 2>|"$TEST_FIXTURE/formula.stderr" || exit
    formula_warning=$(cat "$TEST_FIXTURE/formula.stderr")
    expect_contains "$formula_warning" "$formula_bin resolves to $TEST_PREFIX/Cellar/llvm/1/bin"
    expect_contains "$formula_warning" "Repair the personal formula"
    expect_contains "$formula_warning" "\`homebrew-tool-path-prepend llvm\`"
    unlink "$formula_bin" || exit
    mv "$formula_bin.saved" "$formula_bin" || exit
    homebrew-tool-path-prepend llvm
    expect_personal_commands system personal-clangd
    homebrew-path-prepend
    expect "$HOMEBREW_PREFIX" "$TEST_PERSONAL"
    expect_personal_inheritance personal personal-linked-clangd
    homebrew-tool-path-prepend llvm
    expect_personal_inheritance personal personal-clangd
    homebrew-path-remove
    expect_neutral
  '
  quiet_startup HOMEBREW_PREFIX="$personal" "$shell_bin" -ic '
    . "$TEST_FIXTURE/assertions"
    expect_neutral
    expect "$HOMEBREW_BREW_FILE" "$TEST_PERSONAL/bin/brew"
    expect "$(cmake)" system
    homebrew-path-prepend
    expect "$HOMEBREW_PREFIX" "$TEST_PERSONAL"
    expect "$(cmake)" personal
  '
done

# Restore healthy choices from mixed inherited formula state.
mkdir -p "$personal/opt/fixture-missing/bin" "$personal/opt/fixture-redirected/bin" \
  "$personal/caller-tools"
make_tool "$personal/caller-tools/caller-probe" personal-caller
for shell_bin in "$@"; do
  as_developer HOMEBREW_BREW_FILE="$personal/bin/brew" "$shell_bin" -lc '
    set -e
    missing="$TEST_PERSONAL/opt/fixture-missing/bin"
    redirected="$TEST_PERSONAL/opt/fixture-redirected/bin"
    homebrew-tool-path-prepend fixture-missing fixture-redirected llvm
    path-prepend "$TEST_PERSONAL/caller-tools"
    mv "$missing" "$missing.saved"
    mv "$redirected" "$redirected.saved"
    ln -s "$TEST_PREFIX/opt/llvm/bin" "$redirected"
    "$TEST_SHELL" -ic '\''
      . "$TEST_FIXTURE/assertions"
      expect_personal_commands system personal-clangd
      expect "$HOMEBREW_PERSONAL_PATHS" "$TEST_PERSONAL/opt/llvm/bin"
      expect "$(caller-probe)" personal-caller
      case ":$PATH:" in
        *:"$TEST_PERSONAL/opt/fixture-missing/bin":* | \
        *:"$TEST_PERSONAL/opt/fixture-redirected/bin":*)
          printf "Stale formula directories in PATH: %s\n" "$PATH" >&2
          exit 1
          ;;
      esac
    '\''
    unlink "$redirected"
    mv "$redirected.saved" "$redirected"
    mv "$missing.saved" "$missing"
  '
done

# A fallback under HOME is still implicit and therefore leaves a managed shell neutral.
ln -s "$personal" "$home_dir/.linuxbrew"
for shell_bin in "$@"; do
  quiet_startup "$shell_bin" -lc '
    . "$TEST_FIXTURE/assertions"
    expect_neutral
    expect "$(cmake)" system
  '
  if [[ ${shell_bin##*/} == zsh* ]]; then
    : >"$calls"
    quiet_startup "$shell_bin" -c '
      . "$TEST_FIXTURE/assertions"
      expect_neutral
      expect "$(cmake)" system
    '
    [[ ! -s $calls ]]
  fi
done
unlink "$home_dir/.linuxbrew"

for shell_name in bash zsh; do
  shell_config="$home_dir/.config/$shell_name"
  mkdir -p "$shell_config/conf.local.d"
  printf '%s\n' 'HOMEBREW_PREFIX="$TEST_PERSONAL"' >"$shell_config/local_env.$shell_name"
done
for shell_bin in "$@"; do
  quiet_startup "$shell_bin" -ic '
    . "$TEST_FIXTURE/assertions"
    expect_neutral
    expect "$HOMEBREW_BREW_FILE" "$TEST_PERSONAL/bin/brew"
    expect "$(cmake)" system
    homebrew-shared-path-prepend
    "$TEST_SHELL" -ic '\''
      . "$TEST_FIXTURE/assertions"
      expect_full
      homebrew-shared-path-remove
      expect "$HOMEBREW_BREW_FILE" "$TEST_PERSONAL/bin/brew"
    '\''
  '
done
for shell_name in bash zsh; do
  printf '%s\n' 'homebrew-path-prepend' \
    >"$home_dir/.config/$shell_name/conf.local.d/10-homebrew.$shell_name"
done
for shell_bin in "$@"; do
  quiet_startup "$shell_bin" -ic '
    . "$TEST_FIXTURE/assertions"
    expect "$HOMEBREW_PREFIX" "$TEST_PERSONAL"
    expect "$(cmake)" personal
  '
done
for shell_name in bash zsh; do
  shell_config="$home_dir/.config/$shell_name"
  rm "$shell_config/local_env.$shell_name" "$shell_config/conf.local.d/10-homebrew.$shell_name"
done

mkdir -p "$home_dir/.local/bin" "$home_dir/.local/share/mise/shims"
make_tool "$home_dir/.local/bin/cmake" home
make_tool "$home_dir/.local/bin/local-tool" local
make_tool "$home_dir/.local/share/mise/shims/cmake" shim
cat >"$home_dir/.local/bin/mise" <<'STUB'
#!/bin/sh
set -eu
[ "$1" = activate ]
[ "$3" = --shims ]
printf 'export PATH="$XDG_DATA_HOME/mise/shims:$PATH"\n'
printf 'TEST_MISE_ACTIVATED=1\n'
if command -v local-hook-tool >/dev/null 2>&1; then
  printf '%s\n' 'TEST_MISE_EVAL_TOOL=$(local-hook-tool)'
fi
STUB
chmod 755 "$home_dir/.local/bin/mise"

for shell_bin in "$@"; do
  if [[ ${shell_bin##*/} == zsh* ]]; then
    quiet_startup "$shell_bin" -c '
      . "$TEST_FIXTURE/assertions"
      expect_neutral
      expect "$(cmake)" shim
      expect "$(local-tool)" local
      expect "$(rustc)" rust
      expect "$(cargo)" cargo
    '
    as_developer "$shell_bin" -fc '. "$TEST_FIXTURE/helper"'
  else
    as_developer "$shell_bin" --noprofile --norc -c '. "$TEST_FIXTURE/helper"'
  fi
done

mkdir -p "$fixture/local-paths" "$fixture/local-module" "$fixture/local-appended"
make_tool "$fixture/local-paths/cmake" machine-local
make_tool "$fixture/local-paths/local-tool" machine-local
make_tool "$fixture/local-paths/local-hook-tool" machine-local
make_tool "$fixture/local-module/local-tool" machine-module
make_tool "$fixture/local-appended/appended-tool" machine-appended
make_tool "$fixture/local-appended/system-order-tool" machine-appended
make_tool "$fixture/local-appended/shim-order-tool" machine-appended
make_tool "$system/system-order-tool" system-default
make_tool "$prefix/bin/shared-order-tool" shared-bin
make_tool "$prefix/sbin/shared-order-tool" shared-sbin
make_tool "$home_dir/.local/bin/shim-order-tool" user-default
make_tool "$home_dir/.local/share/mise/shims/shim-order-tool" tracked-shim
make_tool "$home_dir/.local/share/mise/shims/ninja" tracked-shim
mv "$home_dir/.local/bin/mise" "$fixture/local-paths/mise"
for shell_name in bash zsh; do
  shell_config="$home_dir/.config/$shell_name"
  cat >"$shell_config/conf.d/local_paths.$shell_name" <<'PROBE'
TEST_LOCAL_PATH_RUNS=$((${TEST_LOCAL_PATH_RUNS:-0} + 1))
if [[ ${HOMEBREW_SHARED_MODE:-} == full ]]; then
  path-prepend "$TEST_PREFIX/sbin"
fi
path-prepend "$TEST_FIXTURE/local-paths"
export PATH="$PATH:$TEST_FIXTURE/local-appended"
if [[ -n ${TEST_DROP_SHARED_TAIL:-} ]]; then
  case $HOMEBREW_SHARED_MODE in
    full) removed_dir="$TEST_PREFIX/sbin" ;;
    selected) removed_dir="$TEST_PREFIX/opt/llvm/bin" ;;
  esac
  PATH=${PATH/":$removed_dir:"/:}
fi
PROBE
  cat >"$shell_config/conf.d/02-local-tool.$shell_name" <<'PROBE'
if has-cmd local-hook-tool; then
  TEST_NUMBERED_LOCAL_TOOL=$(local-hook-tool)
fi
PROBE
  printf '%s\n' 'path-prepend "$TEST_FIXTURE/local-module"' \
    >"$shell_config/conf.local.d/10-paths.$shell_name"
done

cat >"$fixture/precedence" <<'PROBE'
. "$TEST_FIXTURE/assertions"
expect "$HOMEBREW_SHARED_MODE" "$1"
expect "$(ninja)" ninja
case $2 in
  -ic | -lic)
    expect "$(cmake)" machine-local
    expect "${TEST_LOCAL_PATH_RUNS:-0}" 1
    expect "mise activation ${TEST_MISE_ACTIVATED:-0}" 'mise activation 1'
    expect "mise evaluated tool ${TEST_MISE_EVAL_TOOL:-}" 'mise evaluated tool machine-local'
    expect "numbered module tool ${TEST_NUMBERED_LOCAL_TOOL:-}" 'numbered module tool machine-local'
    expect "$(local-tool)" machine-module
    expect "$(appended-tool)" machine-appended
    expect "$(system-order-tool)" system-default
    expect "$(shim-order-tool)" tracked-shim
    if [[ $1 == full ]]; then
      expect "$(shared-order-tool)" shared-sbin
    fi
    ;;
  -c | -lc)
    expect "${TEST_LOCAL_PATH_RUNS:-0}" 0
    expect "${TEST_MISE_ACTIVATED:-0}" 0
    expect "${TEST_MISE_EVAL_TOOL:-}" ""
    expect "${TEST_NUMBERED_LOCAL_TOOL:-}" ""
    expect "$(cmake)" shared
    expect "$(local-tool)" local
    if [[ $1 == full ]]; then
      expect "$(shared-order-tool)" shared-bin
    fi
    ;;
esac

if [[ $2 == -ic && ${3:-} == parent ]]; then
  # Put the shared entries back ahead of the existing local directory for the child.
  case $1 in
    selected) homebrew-shared-tool-path-prepend cmake ninja ;;
    full) homebrew-shared-path-prepend ;;
  esac
  expect "$(cmake)" shared
  "$TEST_SHELL" -ic '. "$TEST_FIXTURE/precedence" "$@"' probe "$1" -ic
fi
PROBE

for shell_bin in "$@"; do
  quiet_startup "$shell_bin" -lc '
    set -e
    . "$TEST_FIXTURE/assertions"
    expect "$(ninja)" tracked-shim
    homebrew-shared-tool-path-prepend cmake ninja llvm
    for mode in selected full; do
      if [[ $mode == full ]]; then
        homebrew-shared-path-prepend
      fi
      for flags in -ic -lic -c -lc; do
        "$TEST_SHELL" "$flags" '\''. "$TEST_FIXTURE/precedence" "$@"'\'' \
          probe "$mode" "$flags" parent
      done
      TEST_DROP_SHARED_TAIL=1 "$TEST_SHELL" -ic '\''
        . "$TEST_FIXTURE/assertions"
        case ":$PATH:" in *":$removed_dir:"*) exit 1 ;; esac
        expect "$(ninja)" ninja
      '\''
    done
  '
done

make_tool "$home_dir/.local/share/mise/shims/llvm-probe" shim-llvm
make_tool "$home_dir/.local/share/mise/shims/clangd" shim-clangd
make_tool "$fixture/local-paths/clangd" machine-local-clangd
for shell_bin in "$@"; do
  quiet_startup HOMEBREW_BREW_FILE="$personal/bin/brew" "$shell_bin" -lc '
    set -e
    . "$TEST_FIXTURE/assertions"
    expect "$(llvm-probe)" shim-llvm
    expect "$(clangd)" shim-clangd
    homebrew-tool-path-prepend llvm
    expect "$(llvm-probe)" personal-llvm
    for flags in -lc -ic -lic -c; do
      "$TEST_SHELL" "$flags" '\''
        . "$TEST_FIXTURE/assertions"
        expect "llvm lookup $(llvm-probe)" "llvm lookup personal-llvm"
        case $1 in
          -ic | -lic)
            expect "${TEST_MISE_ACTIVATED:-0}" 1
            expect "$(clangd)" machine-local-clangd
            ;;
          -c | -lc) expect "$(clangd)" personal-clangd ;;
        esac
      '\'' personal-child "$flags"
    done
  '
done

[[ $(readlink "$fixture/aliases/brew") == "$prefix/bin/brew" ]]
[[ $("$fixture/aliases/neighbor") == neighbor ]]
[[ $(cat "$fixture/etc/paths.d/homebrew") == "$prefix/bin" ]]
printf 'Shell fixtures passed in %s\n' "$@"
