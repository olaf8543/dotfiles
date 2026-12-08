#!/usr/bin/env bash
# Pick a directory from zoxide's history and send yazi there. yazi's `z` key
# (~/.config/yazi/plugins/zoxide-popup.yazi) runs it as a herdr popup inside
# herdr, and as a floating terminal window anywhere else.
#
# yazi passes two variables:
#   YAZI_ID   the yazi instance to steer, through `ya emit-to`
#   YAZI_CWD  the directory yazi is showing, left out of the list
set -euo pipefail

readonly OMARCHY_FZF_OPTS="${HOME}/.local/state/omarchy/current/theme/fzf.opts"

# The popup inherits the herdr server's environment, not a shell rc, so it
# misses the theme's fzf options unless they are loaded here.
use_theme_fzf_options() {
  if [ -z "${FZF_DEFAULT_OPTS_FILE:-}" ] && [ -f "${OMARCHY_FZF_OPTS}" ]; then
    export FZF_DEFAULT_OPTS_FILE="${OMARCHY_FZF_OPTS}"
  fi
}

# The popup floats over a translucent terminal, and fzf leaves its background at
# the terminal default, so without an explicit color the pane underneath shows
# through the list.
paint_solid_background() {
  local background
  if ! background="$(omarchy-theme-color background 2>/dev/null)"; then
    return 0
  fi
  export FZF_DEFAULT_OPTS="${FZF_DEFAULT_OPTS:-} --color=bg:${background},gutter:${background},preview-bg:${background}"
}

# Prints the chosen directory, or nothing when the user cancels. fzf exits
# non-zero on Escape, which is a normal way to close the popup.
#
# This runs fzf itself rather than `zoxide query --interactive`, whose built-in
# fzf options draw a second border inside herdr's and fill only 45% of the
# popup's height.
pick_directory() {
  local cwd="$1"
  local dir
  if ! dir="$(zoxide query --list --exclude "${cwd}" | fzf \
    --prompt='z > ' \
    --layout=reverse \
    --info=inline \
    --height=100% \
    --no-multi \
    --scheme=path \
    --preview='command ls -Cp --color=always --group-directories-first {}' \
    --preview-window=down,30%,border-top)"; then
    return 0
  fi
  printf '%s' "${dir}"
}

main() {
  if [ -z "${YAZI_ID:-}" ]; then
    printf '\033[31mpick-dir: YAZI_ID is not set, nothing to send the directory to\033[0m\n' >&2
    exit 1
  fi

  use_theme_fzf_options
  paint_solid_background

  local dir
  dir="$(pick_directory "${YAZI_CWD:-${PWD}}")"
  if [ -z "${dir}" ]; then
    exit 0
  fi
  ya emit-to "${YAZI_ID}" cd --raw "${dir}"
}

# Sourced by pick-dir_test.sh, which exercises the functions above directly.
if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  main "$@"
fi
