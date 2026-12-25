#!/usr/bin/env bash
# ~/.config/tmux/scripts/snapshots.sh — save, validate and manage tmux-persist snapshots.

snapshot_info() {
  local name=$1 layout
  if [[ -L "$1" ]]; then
    name=$(readlink "$1") || return
  fi
  # A truncated archive can yield the full layout before tar reports failure.
  case "$name" in
    *.tgz) layout=$(tar xzOf "$1" ./layout 2>/dev/null) || return ;;
    *.txt) layout=$(cat -- "$1" 2>/dev/null) || return ;;
    *) return 1 ;;
  esac
  SNAPSHOT_SESSION=${3:-} awk -F '\t' -v preview="${2:-}" '
    BEGIN { session = ENVIRON["SNAPSHOT_SESSION"] }
    session != "" && ("@" $2 != "@" session) { invalid = 1 }
    $1 == "window" && NF >= 7 {
      windows++
      window[$3] = 1
      if (preview) printf "\n%s / window %s: %s\n", $2, $3, substr($4, 2)
    }
    $1 == "pane" && NF >= 8 {
      pane[$3] = 1
      if (preview) printf "  %s / window %s / pane %s: %s\n", $2, $3, $6, substr($8, 2)
    }
    $1 == "grouped_session" && NF >= 3 && $3 != "" {
      grouped = 1
      if (preview) printf "%s shares windows with %s\n", $2, $3
    }
    END {
      if (invalid || (!windows && !grouped)) exit 1
      for (w in window) if (!(w in pane)) exit 1
      for (w in pane) if (!(w in window)) exit 1
      if (!preview) print windows + 0, "windows"
    }
  ' <<<"$layout"
}

preview() {
  local details
  details=$(snapshot_info "$1" preview) || details='Snapshot corrupted. Restore unavailable.'
  printf '%s\n' "$details"
}

snapshot_session() {
  local stem=${1%.*}
  _unsanitize_session_from_path "${stem%_*}"
}

snapshot_files() {
  local file name stem session prefix
  if [[ -n ${1:-} ]]; then
    prefix=$(_sanitize_session_for_path "$1")
  fi
  for file in "$snapshot_dir"/*_????????T??????.{tgz,txt}; do
    [[ -f "$file" ]] || continue
    name=${file##*/}
    stem=${name%.*}
    [[ "${stem##*_}" =~ ^[0-9]{8}T[0-9]{6}$ ]] || continue
    [[ -z "$prefix" || "${stem%_*}" == "$prefix" ]] || continue
    session=$(snapshot_session "$name")
    if [[ "$name" == tmux_resurrect_*.txt ]]; then
      # Legacy files can share this pattern with a session named tmux_resurrect.
      [[ ! "$file" -ef "$snapshot_dir/last" ]] || continue
      awk -F '\t' '
        $1 == "state" || ($1 ~ /^(window|pane|grouped_session)$/ && $2 != "tmux_resurrect") {
          exit 1
        }
      ' "$file" || continue
    fi
    printf '%s\t%s\t%s\n' "$session" "${stem##*_}" "$name"
  done | LC_ALL=C sort -t $'\t' -k1,1 -k2,2r
}

snapshot_rows() {
  local file session timestamp marker summary
  while IFS=$'\t' read -r session timestamp file; do
    marker=' '
    [[ "$snapshot_dir/$file" -ef "$(last_session_file "$session")" ]] && marker='●'
    summary=$(snapshot_info "$snapshot_dir/$file" '' "$session") || summary=corrupted
    printf '%s\t%s %s-%s-%s %s:%s:%s\t%s / %s\n' "$file" "$marker" \
      "${timestamp:0:4}" "${timestamp:4:2}" "${timestamp:6:2}" \
      "${timestamp:9:2}" "${timestamp:11:2}" "${timestamp:13:2}" "$session" "$summary"
  done < <(snapshot_files)
}

set_latest() {
  local last=$1 target=$2
  [[ -n "$target" && "$(readlink "$last")" == "$target" ]] && return 0
  rm -f -- "$last.hash" || return
  if [[ -n "$target" ]]; then
    ln -sfn -- "$target" "$last"
  else
    rm -f -- "$last"
  fi
}

rollback_restore_target() (
  local last=$1 target=$2 previous=$3
  tmux wait-for -L persist-save || exit
  trap 'tmux wait-for -U persist-save' EXIT
  # A save may have published a newer target during restore.
  if [[ "$(readlink "$last")" == "$target" ]]; then
    set_latest "$last" "$previous"
  fi
)

delete_snapshot() {
  local file=$1 session last candidate newest='' was_latest=false
  session=$(snapshot_session "${file##*/}")
  last=$(last_session_file "$session")
  [[ "$file" -ef "$last" ]] && was_latest=true
  if [[ "$file" == *.txt ]]; then
    rm -f -- "$(snapshot_companion_file "$file")" || return
  fi
  rm -f -- "$file" || return
  if [[ "$was_latest" == true && -L "$last" && ! -e "$last" ]]; then
    while IFS=$'\t' read -r _ _ candidate; do
      valid_snapshot "$snapshot_dir/$candidate" "$session" || continue
      newest=$candidate
      break
    done < <(snapshot_files "$session")
    set_latest "$last" "$newest"
  fi
}

confirm() {
  local answer
  printf '\n%s [y/N] ' "$1"
  IFS= read -r answer || return 1
  [[ "$answer" == y || "$answer" == Y ]]
}

persist_script() {
  local script
  script=$(tmux show-option -gqv "@persist-$1-script-path")
  if [[ ! -x "$script" ]]; then
    printf '%s: install tmux-persist with prefix + Shift+i, then reload.\n' "${BASH_SOURCE[0]}" >&2
    return 1
  fi
  printf '%s\n' "$script"
}

can_restore() {
  [[ -n "$1" && "$1" != all && "$1" != quiet && "$1" != _deferred_focus_restore ]]
}

check_restore_target() {
  local last
  last=$(last_session_file "$1")
  if ! valid_snapshot "$last" "$1"; then
    tmux display-message 'Snapshot missing or corrupted. Choose another with Ctrl+b, Shift+b.'
    return 1
  fi
}

saved_sessions() {
  local last session
  for last in "$(persist_dir)"/*_last; do
    [[ -f "$last" ]] || continue
    session=${last##*/}
    session=$(_unsanitize_session_from_path "${session%_last}")
    can_restore "$session" || continue
    tmux has-session -t "=$session" 2>/dev/null || printf 'saved: %s\n' "$session"
  done
}

initial_session() {
  # A fresh server starts at 0. Don't let it hide or autosave over a saved 0.
  local name=0
  [[ -f "$(last_session_file "$1")" ]] || return 0
  while [[ -f "$(last_session_file "$name")" ]] || tmux has-session -t "=$name" 2>/dev/null; do
    name=$((name + 1))
  done
  tmux rename-session -t "=$1" "$name"
}

open_saved_session() {
  local session=$1 restore_script=$2
  can_restore "$session" || return 1
  if ! tmux has-session -t "=$session" 2>/dev/null; then
    check_restore_target "$session" || return
    # Persist uses prefix matching. Reserve the exact name before it can touch a
    # running session such as "alphabet" while restoring "alpha".
    tmux new-session -d -s "$session" || return
    bash "$restore_script" "$session" || return
  fi
  tmux switch-client -t "=$session"
}

valid_snapshot() {
  local file=$1 session=$2 companion
  if [[ -L "$file" ]]; then
    file=$(readlink "$file") || return
    [[ "$file" == /* ]] || file="${1%/*}/$file"
  fi
  [[ -f "$file" ]] || return 1
  case "$file" in
    *.tgz) gzip -t -- "$file" 2>/dev/null || return ;;
    *.txt)
      companion=$(snapshot_companion_file "$file")
      if [[ -f "$companion" ]]; then
        gzip -t -- "$companion" 2>/dev/null || return
        tar tzf "$companion" >/dev/null 2>&1 || return
      fi
      ;;
  esac
  snapshot_info "$file" '' "$session" >/dev/null
}

prune_snapshots() {
  local session=$1 file count=0
  while IFS=$'\t' read -r _ _ file; do
    valid_snapshot "$snapshot_dir/$file" "$session" || continue
    count=$((count + 1))
    if ((count > 5)); then
      delete_snapshot "$snapshot_dir/$file" || return
    fi
  done < <(snapshot_files "$session")
}

publish_snapshot() {
  local link=$1 last session file companion
  last="$snapshot_dir/${link##*/}"
  session=${link##*/}
  session=$(_unsanitize_session_from_path "${session%_last}")
  file=$(readlink "$link") || return
  valid_snapshot "$pending/$file" "$session" || return

  # Persist cannot see the previous hash while writing in the private directory.
  if [[ "$skip_unchanged" == on && -f "$last" ]] &&
    cmp -s "$link.hash" "$last.hash" &&
    valid_snapshot "$last" "$session"; then
    prune_snapshots "$session"
    return
  fi

  # Persist timestamps have second precision. Never overwrite an earlier save.
  [[ ! -e "$snapshot_dir/$file" ]] || return 1
  # A failed hash update must never pair an old hash with a new target.
  rm -f -- "$last.hash" || return
  if [[ "$file" == *.txt ]]; then
    companion=$(snapshot_companion_file "$file")
    if [[ -f "$pending/$companion" ]]; then
      mv -- "$pending/$companion" "$snapshot_dir/" || return
    fi
  fi
  mv -- "$pending/$file" "$snapshot_dir/" || return
  mv -f -- "$link" "$last" || return
  mv -f -- "$link.hash" "$last.hash" || return
  prune_snapshots "$session"
}

save_snapshots() (
  local script=$1 scope=$2 snapshot_dir pending skip_unchanged link status=0
  # shellcheck disable=SC1091
  source "${script%/*}/helpers.sh" || exit
  snapshot_dir=$(persist_dir) || exit
  mkdir -p -- "$snapshot_dir" || exit
  tmux wait-for -L persist-save || exit
  trap 'tmux wait-for -U persist-save' EXIT
  pending=$(mktemp -d "$snapshot_dir/.pending.XXXXXXXX") || exit
  trap 'rm -rf -- "$pending"; tmux wait-for -U persist-save' EXIT
  skip_unchanged=$(get_tmux_option @persist-skip-unchanged on)

  # Let a second save in the same second get a distinct Persist timestamp.
  if compgen -G "$snapshot_dir/*_$(date +%Y%m%dT%H%M%S).*" >/dev/null; then
    sleep 1
  fi

  # Override the directory only for this invocation of Persist. Other clients
  # continue to see the last good snapshots throughout capture and validation.
  # shellcheck disable=SC2329 # The sourced plugin calls these functions.
  (
    tmux() {
      if [[ "$1" == show-option && "$3" == @persist-dir ]]; then
        printf '%s\n' "$pending"
      else
        command tmux "$@"
      fi
    }
    # Persist updates the link even when writing the layout or scrollback fails.
    # Record the failure per session, including inside the save-all pipeline.
    write_failed() {
      : >"$(last_session_file "$session").failed" || exit 1
      return 1
    }
    cp() { command cp "$@" || write_failed; }
    tar() { command tar "$@" || write_failed; }
    # shellcheck disable=SC1090
    source "$script" quiet "$scope"
  ) || exit
  for link in "$pending"/*_last.failed; do
    [[ -f "$link" ]] || continue
    rm -f -- "${link%.failed}" || exit
    status=1
  done
  for link in "$pending"/*_last; do
    publish_snapshot "$link" || status=1
  done
  if ((status)); then
    tmux display-message 'Some tmux snapshots could not be saved.'
    exit 1
  elif [[ "$scope" != all ]]; then
    tmux display-message 'Tmux session saved.'
  fi
)

save_session_snapshot() {
  local script=$1 session=$2
  if [[ -z "$session" || "$session" == all || "$session" == quiet ]]; then
    tmux display-message 'Cannot save this session by name with tmux-persist.'
    return 1
  fi
  tmux has-session -t "=$session" || return
  save_snapshots "$script" "$session"
}

browse() {
  local caller=$1 save_script restore_script snapshot_dir selection action file session last
  local self preview_command preview_label_command header row previous notice=''
  local -a files rows picker_options
  if ! command -v fzf >/dev/null 2>&1; then
    printf '%s: fzf is required.\n' "${BASH_SOURCE[0]}" >&2
    return 127
  fi
  save_script=$(persist_script save) || return
  restore_script=$(persist_script restore) || return
  # Use Persist's configured directory, including its legacy directory fallback.
  # shellcheck disable=SC1091
  source "${save_script%/*}/helpers.sh"
  snapshot_dir=$(persist_dir)
  self=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/${BASH_SOURCE[0]##*/}
  printf -v preview_command 'bash %q preview %q/{1}' "$self" "$snapshot_dir"
  # The second field ends with the 19-character timestamp, after the restore target marker.
  preview_label_command="timestamp={2}; printf '%s' \"\${timestamp:+ [ \${timestamp: -19} ] }\""
  # Ignore a stale inherited options-file path, while retaining valid fzf preferences.
  if [[ -n "${FZF_DEFAULT_OPTS_FILE:-}" && ! -r "$FZF_DEFAULT_OPTS_FILE" ]]; then
    unset FZF_DEFAULT_OPTS_FILE
  fi
  picker_options=(
    --no-tmux --height=100% --layout=reverse --border=rounded --highlight-line
    --no-sort --delimiter=$'\t' --with-nth=2.. --pointer='▶'
  )
  header='enter=󰿄  ctrl+s=󰆓  alt+bspace=󱂧  tab=✓  esc=󰌍  ● restore target'
  while true; do
    selection=$(snapshot_rows | fzf "${picker_options[@]}" --multi \
      --border-label=' Persist snapshots ' --prompt='∼ ' --marker='✓' --info=inline \
      --header="$notice$header" \
      --bind='enter:print(enter)+accept,ctrl-s:print(ctrl-s)+accept' \
      --bind='alt-backspace:print(delete)+accept' \
      --bind='tab:toggle+down,btab:toggle+up' \
      --bind="focus:transform-preview-label($preview_label_command)" \
      --preview="$preview_command" --preview-window=up,60%,border-bottom \
      --with-shell='bash -c') || {
      # fzf returns 1 when accepting an empty list, even after print(ctrl-s).
      [[ "$selection" == ctrl-s ]] || return 0
    }
    notice=''
    action=${selection%%$'\n'*}
    if [[ "$action" == ctrl-s ]]; then
      save_session_snapshot "$save_script" "$caller" || return
      continue
    fi
    files=()
    rows=()
    while IFS= read -r row; do
      file=${row%%$'\t'*}
      if [[ -n "$file" && -f "$snapshot_dir/$file" ]]; then
        files+=("$snapshot_dir/$file")
        rows+=("$row")
      fi
    done <<<"${selection#*$'\n'}"
    [[ ${#files[@]} -gt 0 ]] || continue
    case "$action" in
      enter)
        if [[ ${#files[@]} -gt 1 ]]; then
          notice=$'Select only one snapshot to restore.\n'
          continue
        fi
        file=${files[0]##*/}
        session=$(snapshot_session "$file")
        if ! can_restore "$session"; then
          notice=$'tmux-persist reserves this session name.\n'
          continue
        fi
        if ! valid_snapshot "${files[0]}" "$session"; then
          notice=$'Snapshot corrupted. Choose another snapshot.\n'
          continue
        fi
        confirm 'Restore this session? A session with one pane may have that pane replaced.' ||
          continue
        [[ -f "${files[0]}" ]] || continue
        last=$(last_session_file "$session")
        (
          # Serialize picker actions without blocking saves from restore hooks.
          tmux wait-for -L persist-picker || exit
          trap 'tmux wait-for -U persist-picker' EXIT
          previous=$(
            tmux wait-for -L persist-save || exit
            trap 'tmux wait-for -U persist-save' EXIT
            [[ -f "${files[0]}" ]] || exit 1
            readlink "$last" || true
            set_latest "$last" "$file"
          ) || exit
          # A terminal hangup must also roll back the temporary restore target.
          trap '
            rollback_restore_target "$last" "$file" "$previous" ||
              printf "Could not restore the previous snapshot target for %s.\n" "$session" >&2
            tmux wait-for -U persist-picker
          ' EXIT
          bash "$restore_script" "$session" && trap 'tmux wait-for -U persist-picker' EXIT
          exit "$?"
        )
        return
        ;;
      delete)
        selection=$(printf '%s\n' "${rows[@]}" | fzf "${picker_options[@]}" \
          --no-input --no-preview --no-multi --info=hidden \
          --border-label=' Delete snapshots ' --header='y=󰿄 delete  esc=󰌍 cancel' \
          --bind='enter:ignore,double-click:ignore' \
          --bind='y:print(delete)+accept,Y:print(delete)+accept,n:abort,N:abort') || continue
        [[ ${selection%%$'\n'*} == delete ]] || continue
        (
          tmux wait-for -L persist-picker || exit
          trap 'tmux wait-for -U persist-picker' EXIT
          for file in "${files[@]}"; do
            delete_snapshot "$file" || exit
          done
        ) || return
        ;;
    esac
  done
}

case "${1:-}" in
  initial | saved | session-preview | open)
    if [[ "$1" == session-preview && "$2" != 'saved: '* ]]; then
      exec "$HOME/.tmux/plugins/tmux-sessionx/scripts/preview.sh" "$2"
    fi
    script=$(tmux show-option -gqv @persist-restore-script-path)
    [[ -x "$script" ]] || exit 0
    # shellcheck disable=SC1091
    source "${script%/*}/helpers.sh"
    case "$1" in
      initial) initial_session "$2" ;;
      saved) saved_sessions ;;
      session-preview) preview "$(last_session_file "${2#saved: }")" ;;
      open) open_saved_session "$2" "$script" ;;
    esac
    ;;
  preview) preview "$2" ;;
  quiet)
    script=$(persist_script save) || exit
    save_snapshots "$script" all
    ;;
  save)
    script=$(persist_script save) || exit
    save_session_snapshot "$script" "${2:-}"
    ;;
  restore)
    if ! can_restore "${2:-}"; then
      tmux display-message 'Cannot restore this session by name with tmux-persist.'
      exit 1
    fi
    script=$(persist_script restore) || exit
    # shellcheck disable=SC1091
    source "${script%/*}/helpers.sh"
    check_restore_target "$2" || exit
    bash "$script" "$2"
    ;;
  *) browse "${2:-}" ;;
esac
