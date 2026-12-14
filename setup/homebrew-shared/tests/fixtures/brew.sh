#!/bin/bash
# Simulate a dependency update partway through Bundle, persisting each installed keg.
set -eu
prefix=${0%/bin/brew}
if [[ $1 == shellenv ]]; then
  printf 'export HOMEBREW_PREFIX=%q HOMEBREW_CELLAR=%q HOMEBREW_REPOSITORY=%q\n' \
    "$prefix" "$prefix/Cellar" "$prefix/Homebrew"
  printf 'export PATH=%q\n' "$prefix/bin:$prefix/sbin:$PATH"
  exit
fi
[[ $PWD == /usr && $USER == testbrew && $HOME == "${prefix%/*}/owner" ]]
[[ $HOMEBREW_NO_SUDO == 1 && $HOMEBREW_NO_AUTO_UPDATE == 1 && $HOMEBREW_NO_INSTALL_CLEANUP == 1 ]]
[[ -z ${PRIVATE_SENTINEL:-} ]]
[[ -z ${HOMEBREW_FORCE_BREWED_GIT+x} && -z ${HOMEBREW_FORCE_BREWED_CURL+x} ]]
system_path=/usr/bin:/bin:/usr/sbin:/sbin
fixture_system_path="${prefix%/*}/system/bin:$system_path"
bootstrap_bin="${prefix%/*}/opt/bootstrap/bin"
case $PATH in
  "$bootstrap_bin:$system_path" | "$bootstrap_bin:$fixture_system_path")
    if [[ ${HOMEBREW_GIT_PATH:-} != "$bootstrap_bin/git" ||
      ${HOMEBREW_CURL_PATH:-} != "$bootstrap_bin/curl" ]]; then
      echo 'Fixture Brew did not receive the selected bootstrap Git and curl.' >&2
      exit 89
    fi
    printf 'bootstrap %s\n' "$*" >>"$HOME/brew-operations"
    ;;
  "$system_path" | "$fixture_system_path")
    [[ -z ${HOMEBREW_GIT_PATH+x} && -z ${HOMEBREW_CURL_PATH+x} ]]
    printf 'system %s\n' "$*" >>"$HOME/brew-operations"
    ;;
  *) exit 88 ;;
esac

install_tool() {
  local name=$1 version=$2
  mkdir -p "$prefix/Cellar/$name/$version/bin" "$prefix/opt"
  local executable="$prefix/Cellar/$name/$version/bin/$name"
  case "$name" in
    git)
      cat >"$executable" <<'GIT'
#!/bin/sh
case "$1" in
  --version) echo 'git version 2.45.0' ;;
  ls-remote)
    test "$GIT_TERMINAL_PROMPT" = 0 && test "$2" = https://github.com/Homebrew/brew.git &&
      test "$3" = HEAD || exit 2
    if test -f "$HOME/fail-brewed-git-https"; then
      echo 'Fixture git HTTPS failure' >&2
      exit 18
    fi
    ;;
  *) echo 'git 1' ;;
esac
GIT
      ;;
    curl)
      cat >"$executable" <<'CURL'
#!/bin/sh
case "$1" in
  --version)
    test ! -f "$HOME/broken-curl" || exit 18
    echo 'curl 8.9.0'
    ;;
  -q)
    if test -f "$HOME/fail-brewed-curl-https"; then
      echo 'Fixture curl HTTPS failure' >&2
      exit 18
    fi
    ;;
  *) echo 'curl 1' ;;
esac
CURL
      ;;
    *) printf '#!/bin/sh\necho "%s %s"\n' "$name" "$version" >"$executable" ;;
  esac
  chmod 0755 "$executable"
  case "$name" in
    gcc)
      ln -sfn gcc "$prefix/Cellar/$name/$version/bin/gcc-15"
      ln -sfn gcc "$prefix/Cellar/$name/$version/bin/g++-15"
      ;;
    llvm)
      local tool
      for tool in clang clang++ clangd; do
        ln -sfn llvm "$prefix/Cellar/$name/$version/bin/$tool"
      done
      ;;
    lld) ln -sfn lld "$prefix/Cellar/$name/$version/bin/ld.lld" ;;
    binutils)
      ln -sfn binutils "$prefix/Cellar/$name/$version/bin/as"
      ln -sfn binutils "$prefix/Cellar/$name/$version/bin/ld"
      ;;
  esac
  ln -sfn "../Cellar/$name/$version" "$prefix/opt/$name"
}

case "$1" in
  --prefix) echo "$prefix" ;;
  --version) echo 'Homebrew fixture' ;;
  update) : ;;
  list)
    [[ "$*" == 'list --formula --versions' ]]
    for keg in "$prefix"/opt/*; do
      [[ -L $keg ]] || continue
      "$keg/bin/${keg##*/}"
    done
    ;;
  bundle)
    manifest=${!#}
    manifest=${manifest#--file=}
    # A separate owner could not read the mode-0700 checkout.
    [[ $manifest == "$prefix/etc/homebrew-shared/"* && -r $manifest ]]
    case "$2" in
      install | upgrade)
        [[ $2 == upgrade || $3 == --no-upgrade ]]
        while read -r _ name; do
          name=${name//\"/}
          version=1
          if [[ $name == ninja ]]; then
            install_tool fixture-lib 2
            [[ ! -e $HOME/fail-bundle ]] || exit 17
          elif [[ ! -d $prefix/opt/fixture-lib ]]; then
            install_tool fixture-lib 1
          fi
          install_tool "$name" "$version"
          if [[ $name == curl && -e $HOME/fail-bundle-curl ]]; then
            touch "$HOME/broken-curl"
            exit 19
          fi
          if [[ $name == curl ]]; then
            rm -f "$HOME/broken-curl"
          fi
        done <"$manifest"
        ;;
      check)
        while read -r _ name; do
          name=${name//\"/}
          [[ -x $prefix/opt/$name/bin/$name ]] || exit 1
        done <"$manifest"
        ;;
      list) sed 's/^brew "\(.*\)"$/\1/' "$manifest" ;;
      *) exit 2 ;;
    esac
    ;;
  *) exit 2 ;;
esac
