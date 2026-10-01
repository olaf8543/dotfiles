#!/usr/bin/env bash
# Clear out every message and image gmessagesd has saved, so the next open of
# the Messages panel fills it again from Google.
#
#   ./ign/clear-gmessages-cache.sh
#
# Removes the message store (messages.db and its WAL files) and the cache
# directory (downloaded photos and contact photos). Keeps the pairing
# (session.json) and the vCard export (contacts.vcf), so no re-login.
#
# The daemon holds the store open, so it is stopped first, with SIGTERM: that
# is the signal it saves the rotated cookies on. SIGKILL would lose them. The
# panel starts a new daemon the next time it opens. That daemon reads the 50
# newest threads from Google, and each thread's newest page as it is opened.
# Older history comes back as it is scrolled up to.
#
# GMESSAGESD_BIN names the daemon to stop, the way the shell takes it.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GMESSAGESD_BIN="${GMESSAGESD_BIN:-${HERE}/gmessagesd/gmessagesd}"
STATE_DIR="${XDG_STATE_HOME:-${HOME}/.local/state}/gmessagesd"
CACHE_DIR="${XDG_CACHE_HOME:-${HOME}/.cache}/gmessagesd"

# How long the daemon gets to save its cookies and exit.
STOP_SECONDS=10

bold=$'\e[1m'
green=$'\e[32m'
red=$'\e[31m'
reset=$'\e[0m'

say() {
  echo "${green}==>${reset} $*" >&2
}

die() {
  echo "${red}error:${reset} $*" >&2
  exit 1
}

daemon_pids() {
  pgrep -f -- "^${GMESSAGESD_BIN} serve" || true
}

stop_daemon() {
  local pids
  pids="$(daemon_pids)"
  if [ -z "${pids}" ]; then
    say "no daemon running"
    return
  fi
  say "stopping the daemon (pid ${pids//$'\n'/ })"
  for pid in ${pids}; do
    kill -TERM "${pid}"
  done
  for _ in $(seq $((STOP_SECONDS * 10))); do
    if [ -z "$(daemon_pids)" ]; then
      return
    fi
    sleep 0.1
  done
  die "the daemon is still running after ${STOP_SECONDS}s; nothing removed"
}

remove() {
  local path="$1"
  if [ ! -e "${path}" ]; then
    return
  fi
  say "removing ${path} ($(du -sh "${path}" | cut -f1))"
  rm -rf -- "${path}"
}

main() {
  stop_daemon
  remove "${STATE_DIR}/messages.db"
  remove "${STATE_DIR}/messages.db-wal"
  remove "${STATE_DIR}/messages.db-shm"
  remove "${CACHE_DIR}"
  say "${bold}cleared${reset}; open the Messages panel to fill it from Google"
}

main "$@"
