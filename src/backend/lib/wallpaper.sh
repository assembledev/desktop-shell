#!/usr/bin/env bash

find_wallpapers() {
  [ -d "$wallpaper_dir" ] || return 0
  find "$wallpaper_dir" \
    -type f \
    \( -iname '*.avif' -o -iname '*.bmp' -o -iname '*.gif' -o -iname '*.heic' \
       -o -iname '*.jpeg' -o -iname '*.jpg' -o -iname '*.jxl' -o -iname '*.png' \
       -o -iname '*.tif' -o -iname '*.tiff' -o -iname '*.webp' \) \
    -print0 2>/dev/null | sort -zu
}

list_wallpapers_json() {
  find_wallpapers |
    jq -Rs --arg dir "$wallpaper_dir/" '
        split("\u0000")[:-1]
        | map({
            path: .,
            relativePath: (if startswith($dir) then .[($dir | length):] else . end),
            name: (split("/")[-1])
          })
      '
}

read_current_wallpaper() {
  if [ -f "$current_wallpaper_file" ]; then
    cat "$current_wallpaper_file"
  else
    printf '%s\n' "$default_wallpaper"
  fi
}

wallpaper_path() {
  if [ ! -f "$1" ] || [ ! -r "$1" ]; then
    printf 'desktop-shell: Wallpaper image is not readable\n' >&2
    return 1
  fi
  case "$1" in
    /*) printf '%s\n' "$1" ;;
    *) realpath -- "$1" ;;
  esac
}

preview_wallpaper() {
  local path
  path="$(wallpaper_path "$1")" || return
  desktop_shell_ipc_call wallpaper preview "$path"
}

reload_wallpaper() {
  local path
  path="$(read_current_wallpaper)" || return
  wallpaper_path "$path" >/dev/null || return
  desktop_shell_ipc_call wallpaper reload
}

apply_wallpaper() {
  local path temporary
  path="$(wallpaper_path "$1")" || return
  mkdir -p "$wallpaper_state_dir" || return 1
  temporary="$(mktemp "$wallpaper_state_dir/.current.XXXXXX")" || return
  if ! printf '%s\n' "$path" >"$temporary" || ! mv -fT -- "$temporary" "$current_wallpaper_file"; then
    rm -f -- "$temporary"
    return 1
  fi
  if [ -n "$login_wallpaper_sync" ]; then
    # Greeter cache synchronization is best-effort after the session selection.
    timeout --kill-after=1s 5s "$login_wallpaper_sync" "$path" >/dev/null 2>&1 || true
  fi
}
