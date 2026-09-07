#!/bin/bash

# Shared helpers for the dots scripts: colored diagnostics on stderr, the repo
# root, and the small predicates every step needs.
#
# Sourced, never executed. The caller has already set `set -euo pipefail`.

if [[ -t 2 ]]; then
  C_RED=$'\e[31m'
  C_GREEN=$'\e[32m'
  C_YELLOW=$'\e[33m'
  C_BLUE=$'\e[34m'
  C_DIM=$'\e[2m'
  C_BOLD=$'\e[1m'
  C_OFF=$'\e[0m'
else
  C_RED=""
  C_GREEN=""
  C_YELLOW=""
  C_BLUE=""
  C_DIM=""
  C_BOLD=""
  C_OFF=""
fi

# Repo root, resolved from this file rather than from the caller's CWD.
DOTS_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DOTS_HOME="${DOTS_ROOT}/home"
DOTS_MANIFEST="${DOTS_ROOT}/manifest.txt"
DOTS_EXCLUDE="${DOTS_ROOT}/exclude.txt"

# Where `dots install` moves anything it is about to overwrite.
DOTS_BACKUP_ROOT="${DOTS_BACKUP_ROOT:-${HOME}/config-backups}"

# Set by `dots --dry-run`; every mutating helper honours it.
DOTS_DRY_RUN="${DOTS_DRY_RUN:-0}"

log_info() {
  echo "${C_BLUE}==>${C_OFF} $*" >&2
}

log_step() {
  echo "" >&2
  echo "${C_BOLD}${C_BLUE}::${C_OFF} ${C_BOLD}$*${C_OFF}" >&2
}

log_ok() {
  echo "  ${C_GREEN}ok${C_OFF}   $*" >&2
}

log_skip() {
  echo "  ${C_DIM}skip${C_OFF} $*" >&2
}

log_warn() {
  echo "  ${C_YELLOW}warn${C_OFF} $*" >&2
}

log_err() {
  echo "  ${C_RED}fail${C_OFF} $*" >&2
}

die() {
  echo "${C_RED}error:${C_OFF} $*" >&2
  exit 1
}

# True when the named command exists on PATH.
have_cmd() {
  local name="$1"
  if command -v "${name}" > /dev/null 2>&1; then
    return 0
  fi
  return 1
}

require_cmd() {
  local name="$1"
  if ! have_cmd "${name}"; then
    die "${name} is required but not on PATH"
  fi
}

# Announce a command, then run it unless this is a dry run.
run() {
  if [[ "${DOTS_DRY_RUN}" == "1" ]]; then
    echo "  ${C_DIM}would run:${C_OFF} $*" >&2
    return 0
  fi
  "$@"
}

# The tracked paths, one per line, relative to $HOME, with the mode column
# stripped. Comments and blank lines are gone, so no caller has to think about
# them.
manifest_paths() {
  local line
  for line in $(manifest_entries); do
    echo "${line#*:}"
  done
}

# Every entry as `mode:path`, so a caller that cares about the mode can split on
# the colon. A path is never allowed to contain one -- these are $HOME-relative
# config paths, not arbitrary strings.
manifest_entries() {
  awk '
    /^[[:space:]]*(#|$)/ { next }
    NF == 1 { print "copy:" $1; next }
    { print $1 ":" $2 }
  ' "${DOTS_MANIFEST}"
}

# The mode of one tracked path: "link" or "copy".
manifest_mode() {
  local wanted="$1"
  local entry

  for entry in $(manifest_entries); do
    if [[ "${entry#*:}" == "${wanted}" ]]; then
      echo "${entry%%:*}"
      return 0
    fi
  done

  echo "copy"
}

# Where a linked path points: the repo copy, as an absolute path.
link_target() {
  local rel="$1"
  echo "${DOTS_HOME}/${rel}"
}

# True when ~/<rel> is already a symlink pointing at this repo's copy of it.
is_linked() {
  local rel="$1"
  local live="${HOME}/${rel}"

  if [[ ! -L "${live}" ]]; then
    return 1
  fi

  local resolved
  resolved="$(readlink -f "${live}")"

  if [[ "${resolved}" == "$(readlink -f "$(link_target "${rel}")")" ]]; then
    return 0
  fi

  return 1
}

# rsync flags for repo <- live. --delete makes the repo a mirror rather than a
# union, so a file you deleted on this machine actually disappears from the
# repo. --links keeps symlinks as symlinks instead of copying what they point
# at.
rsync_flags() {
  echo "--archive --links --delete --delete-excluded --human-readable"
  echo "--exclude-from=${DOTS_EXCLUDE}"
}

# rsync flags for live <- repo. Deliberately WITHOUT --delete: installing onto a
# machine that is already running must not remove files the repo happens not to
# know about -- downloaded themes, plugin clones, per-machine state living in
# the same directory.
rsync_flags_merge() {
  echo "--archive --links --human-readable"
  echo "--exclude-from=${DOTS_EXCLUDE}"
}
