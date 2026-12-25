#!/usr/bin/env bash
# ~/.config/tmux/scripts/sessionx.sh — include saved sessions in SessionX.

snapshots="$HOME/.config/tmux/scripts/snapshots.sh"
sessionx="$HOME/.tmux/plugins/tmux-sessionx/scripts"

if [[ -n ${1:-} ]]; then
  bash "$snapshots" initial "$1" || exit
fi

# Let SessionX build its picker and handle ordinary results. Keep saved rows out
# of its new-session fallback, including after switching back from window mode.
pick_session() {
  local arg result preview back
  local -a options
  printf -v preview 'bash %q session-preview {}' "$snapshots"
  printf -v back '%s:reload(%q)+change-preview(%s)' "${bind_back:-alt-b}" \
    "$sessionx/sessions_with_branches.sh" "$preview"
  options=(--bind "$back" --with-shell "bash \"$HOME/.config/tmux/scripts/sessionx-shell.sh\" --with-saved")
  for arg in "$@"; do
    # Keep disabled, tree and window previews as configured.
    if [[ "$arg" == --preview=*/preview.sh\ * && "$arg" != *' -'[tw]' '* ]]; then
      options+=(--preview "$preview")
    fi
  done
  result=$(
    {
      bash "$snapshots" saved
      cat
    } | command "$@" "${options[@]}"
  ) || return
  result=${result##*$'\n'}
  if [[ "$result" == 'saved: '* ]]; then
    bash "$snapshots" open "${result#saved: }" >&2
  else
    printf '%s\n' "$result"
  fi
}

fzf() { pick_session fzf "$@"; }
fzf-tmux() { pick_session fzf-tmux "$@"; }

# shellcheck disable=SC1091
source "$sessionx/sessionx.sh"
