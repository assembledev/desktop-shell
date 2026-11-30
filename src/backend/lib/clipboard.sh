#!/usr/bin/env bash

clipboard_list_json() {
  local entries
  if ! entries="$(cliphist list 2>&1)"; then
    case "$entries" in
      "opening db: please store something first") entries="" ;;
      *)
        printf 'desktop-shell: could not read clipboard history\n' >&2
        return 1
        ;;
    esac
  fi
  jq -Rsc -f "${BASH_SOURCE[0]%/*}/clipboard-list.jq" <<<"$entries"
}

clipboard_watch() {
  local version database directory filename pattern
  version="$(LC_ALL=C cliphist version 2>&1)" || return
  database="$(awk -F '\t' '$1 == "db-path" { sub(/^[^\t]*\t/, ""); print; exit }' <<<"$version")"
  [ -n "$database" ] || return 1
  directory="$(dirname -- "$database")"
  filename="${database##*/}"
  mkdir -p -m 0700 -- "$directory" || return
  pattern="$(sed 's/[][\\.^$*+?(){}|]/\\&/g' <<<"$filename")"
  LC_ALL=C exec inotifywait --monitor --event close_write,create,delete,moved_to,moved_from \
    --include "/$pattern\$" --format '%f' -- "$directory"
}

clipboard_copy() (
  [[ "$1" =~ ^[0-9]+$ ]] || return 2
  local payload
  payload="$(mktemp "${XDG_RUNTIME_DIR:-${TMPDIR:-/tmp}}/desktop-shell-copy.XXXXXX")" || return
  trap 'rm -f -- "$payload"' EXIT
  cliphist decode "$1" >"$payload" || return
  wl-copy <"$payload"
)

clipboard_delete() {
  [[ "$1" =~ ^[0-9]+$ ]] || return 2
  printf '%s\n' "$1" | cliphist delete
}

clipboard_preview() (
  set -o pipefail
  [[ "$1" =~ ^[0-9]+$ ]] || return 2
  local format="$2"
  case "$format" in
    jpg) format=jpeg ;;
    png | jpeg | webp | bmp | gif) ;;
    *) return 2 ;;
  esac
  # Convert just the first frame and pass Qt a small, valid image. Passing the
  # original as a data URL would let Qt log the payload on decoder errors.
  cliphist decode "$1" 2>/dev/null |
    head -c 5000001 |
    timeout --kill-after=1s 3s magick \
      -limit thread 1 -limit memory 64MiB -limit map 0 -limit disk 0 \
      -limit width 8192 -limit height 8192 \
      "$format:-[0]" -thumbnail '336x184>' -strip PNG32:- 2>/dev/null |
    base64 -w0
)
