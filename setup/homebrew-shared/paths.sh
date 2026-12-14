#!/bin/bash
# Resolve existing and prospective Homebrew destinations on Linux and macOS.

resolve_destination() {
  local remaining="${1#/}" directory='' component link depth=0
  while [[ -n "$remaining" ]]; do
    component="${remaining%%/*}"
    if [[ "$remaining" == */* ]]; then
      remaining="${remaining#*/}"
    else
      remaining=''
    fi
    case "$component" in
      '' | .) continue ;;
      ..) directory="${directory%/*}" ;;
      *)
        if [[ -L "$directory/$component" ]]; then
          ((++depth <= 40)) || return 1
          link="$(/usr/bin/readlink "$directory/$component")" || return 1
          if [[ "$link" == /* ]]; then
            directory=''
          fi
          remaining="$link${remaining:+/$remaining}"
        else
          directory="$directory/$component"
        fi
        ;;
    esac
  done
  printf '%s\n' "${directory:-/}"
}

validate_write_paths() {
  local path boundary="$1" destination
  shift
  for path in "$@"; do
    destination="$(resolve_destination "$path")" ||
      fail "Cannot resolve $path. Repair the link before retrying."
    case "$destination" in
      "$boundary" | "$boundary/"*) ;;
      *)
        fail "Write path $path points outside $boundary to $destination." \
          'Resolve the link before retrying.'
        ;;
    esac
  done
}

# The installer and Bundle create directories and links throughout the prefix.
validate_prefix_write_paths() {
  local prefix=$1
  validate_write_paths "$prefix" \
    "$prefix"/{.git,bin,bin/brew,sbin,etc,etc/bash_completion.d,etc/homebrew-shared} \
    "$prefix"/{lib,lib/pkgconfig,libexec,include,opt} \
    "$prefix"/{share,share/aclocal,share/doc,share/info,share/locale,share/man} \
    "$prefix"/share/{man/man{1,2,3,4,5,6,7,8},zsh,zsh/site-functions} \
    "$prefix"/{var,var/log,var/homebrew,var/homebrew/linked,Cellar,Caskroom,Frameworks} \
    "$prefix"/{Homebrew,Homebrew/.git,Homebrew/Library/Taps,Library/Taps}

  # Bundle can merge new keg directories into existing directories below these roots.
  # Follow in-prefix directories once and stop before traversing an external destination.
  [[ -x /usr/bin/perl ]] ||
    fail 'Missing /usr/bin/perl. Install system Perl to validate Homebrew write paths and retry.'
  [[ -d $prefix ]] || return 0
  local conflict
  conflict=$(/usr/bin/perl -MCwd=abs_path -MFile::Find -e '
    my $prefix = shift;
    my @roots = grep { -d } @ARGV;
    local $SIG{__WARN__} = sub { die @_ };
    find({
      no_chdir => 1, follow_fast => 1, follow_skip => 2,
      wanted => sub {
        return unless -l $_ && -d $_;
        my $target = abs_path($_) // die "Cannot resolve $_: $!\n";
        return if $target eq $prefix || index($target, "$prefix/") == 0;
        print "Write path $_ points outside $prefix to $target.";
        exit;
      }
    }, @roots) if @roots;
  ' "$prefix" "$prefix"/{bin,sbin,etc,include,lib,libexec,share,Frameworks,var}) ||
    fail "Cannot inspect link directories in $prefix. Check Perl and read access, then retry."
  [[ -z $conflict ]] || fail "$conflict Resolve the link before retrying."
}
