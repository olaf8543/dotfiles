#!/usr/bin/env bash
# Attach the floating terminal belonging to one directory, creating it on first
# use. Invoked by the prefix+t popup keybinding in ~/.config/herdr/config.toml.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly CONF="${HERE}/float.conf"
readonly SOCKET="herdrfloat"

# tmux session names cannot contain '.' or ':' and must stay identical across
# reopens of the same directory, so pair a readable basename with a hash of the
# full path.
session_name_for() {
  local dir="$1"
  local base
  local hash
  base="$(printf '%s' "$(basename "${dir}")" | tr -c 'A-Za-z0-9_-' '_')"
  hash="$(printf '%s' "${dir}" | sha1sum | cut -c1-8)"
  printf 'f_%s_%s' "${base}" "${hash}"
}

# The popup gets the focused pane's live cwd from herdr; PWD is the fallback for
# running this script by hand.
target_dir() {
  local dir="${HERDR_ACTIVE_PANE_CWD:-${PWD}}"
  if [ ! -d "${dir}" ]; then
    printf 'float: %s is gone, opening in %s instead\n' "${dir}" "${HOME}" >&2
    dir="${HOME}"
  fi
  printf '%s' "${dir}"
}

main() {
  local dir
  local session
  dir="$(target_dir)"
  session="$(session_name_for "${dir}")"
  exec tmux -L "${SOCKET}" -f "${CONF}" new-session -A -s "${session}" -c "${dir}"
}

# Sourced by float_test.sh, which exercises the functions above directly.
if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  main "$@"
fi
