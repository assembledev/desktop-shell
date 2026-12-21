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
  local format="$2" sample='256x160>' size='112x72>'
  case "$format" in
    text)
      cliphist decode "$1" 2>/dev/null | {
        head -c 32768
        if read -r -N 1; then printf '\n…'; fi
      } || [[ $? == 141 ]]
      return
      ;;
    jpg) format=jpeg ;;
    png | jpeg | webp | bmp | gif) ;;
    *) return 2 ;;
  esac
  if [[ "$3" == large ]]; then
    sample='1920x1200>'
    size='1280x800>'
  fi
  # A 4K PNG with alpha can need both RGB and RGBA caches (222 MiB in Q16 HDRI).
  # Downsample before filtering and never pass the original bytes to Qt's logs.
  cliphist decode "$1" 2>/dev/null |
    head -c 5000001 |
    timeout --kill-after=1s 3s magick \
      -limit thread 1 -limit memory 224MiB -limit map 0 -limit disk 0 \
      -limit width 8192 -limit height 8192 \
      "$format:-[0]" -sample "$sample" -thumbnail "$size" -strip PNG32:- 2>/dev/null |
    base64 -w0
)
