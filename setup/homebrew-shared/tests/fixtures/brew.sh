#!/bin/bash
# Simulate a dependency update partway through Bundle, persisting each installed keg.
set -eu
prefix=${0%/bin/brew}
[[ $PWD == /usr && $USER == testbrew && $HOME == "${prefix%/*}/owner" ]]
[[ $HOMEBREW_NO_SUDO == 1 && $HOMEBREW_NO_AUTO_UPDATE == 1 && $HOMEBREW_NO_INSTALL_CLEANUP == 1 ]]
[[ -z ${PRIVATE_SENTINEL:-} ]]

install_tool() {
  local name=$1 version=$2
  mkdir -p "$prefix/Cellar/$name/$version/bin" "$prefix/opt"
  printf '#!/bin/sh\necho "%s %s"\n' "$name" "$version" >"$prefix/Cellar/$name/$version/bin/$name"
  chmod 0755 "$prefix/Cellar/$name/$version/bin/$name"
  ln -sfn "../Cellar/$name/$version" "$prefix/opt/$name"
}

case "$1" in
  --prefix) echo "$prefix" ;;
  --version) echo 'Homebrew fixture' ;;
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
    [[ $manifest == "${prefix%/*}/etc/homebrew-shared/"* && -r $manifest ]]
    case "$2" in
      install)
        [[ $3 == --no-upgrade ]]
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
