#!/usr/bin/env bash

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
