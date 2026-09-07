#!/bin/bash

# Put the tracked paths onto this machine, each in the mode manifest.txt gives
# it.
#
#   link   ~/<path> becomes a symlink to home/<path> in this repo
#   copy   home/<path> is rsynced onto ~/<path>, merging rather than mirroring
#
# Merge, not mirror, for the copied ones: a file living beside a tracked one but
# absent from the repo is left alone. Anything about to be replaced -- a real
# file where a link is going, an older copy -- is saved to
# ~/config-backups/dots-<timestamp>/ first.
#
# Run through the entrypoint: ./dots install 30

set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "${HERE}/lib/common.sh"

BACKUP_DIR="${DOTS_BACKUP_ROOT}/dots-$(date +%Y%m%d-%H%M%S)"

# --- shared ---------------------------------------------------------------------

# A backup is only worth having if it is complete, so this one applies no
# exclude patterns: it is the copy you reach for when the install went wrong.
back_up_path() {
  local rel="$1"
  local live="${HOME}/${rel}"

  if [[ ! -e "${live}" ]]; then
    return 0
  fi

  local backup="${BACKUP_DIR}/${rel}"
  run mkdir -p "$(dirname "${backup}")"

  if [[ -d "${live}" ]]; then
    run rsync --archive --links "${live}/" "${backup}/"
  else
    run rsync --archive --links "${live}" "${backup}"
  fi
}

# --- link mode --------------------------------------------------------------------

# Replace ~/<rel> with a symlink into the repo. Whatever was there is backed up
# first, and if it holds files the repo does not have yet -- a fresh machine's
# own defaults, or a directory this repo only partly covers -- those are folded
# into the repo copy rather than thrown away.
link_path() {
  local rel="$1"
  local src="${DOTS_HOME}/${rel}"
  local live="${HOME}/${rel}"

  if is_linked "${rel}"; then
    log_skip "${rel} ${C_DIM}(already linked)${C_OFF}"
    return 0
  fi

  if [[ ! -e "${src}" ]]; then
    log_skip "${rel} ${C_DIM}(not in the repo)${C_OFF}"
    return 0
  fi

  back_up_path "${rel}"
  absorb_into_repo "${rel}"

  run mkdir -p "$(dirname "${live}")"
  swap_in_link "${rel}"

  log_ok "${rel} ${C_DIM}-> home/${rel}${C_OFF}"
}

# Put the symlink where the real path is, leaving the shortest possible window
# in which the path does not exist.
#
# The obvious `rm -rf` then `ln -s` is wrong: deleting ~/shell means deleting a
# 430 MB build directory, which takes seconds, and anything watching the path
# sees it vanish. Hyprland watches ~/.config/hypr, reloads on the change, finds
# no hyprland.lua and raises a config-error overlay that nothing clears
# afterwards. Renaming instead is a single instant operation, so the gap is a
# rename and a symlink call rather than a recursive delete.
swap_in_link() {
  local rel="$1"
  local src="${DOTS_HOME}/${rel}"
  local live="${HOME}/${rel}"
  local stash="${live}.dots-replaced-$$"

  if [[ ! -e "${live}" ]]; then
    if [[ ! -L "${live}" ]]; then
      run ln -s "${src}" "${live}"
      return 0
    fi
  fi

  # -T so a directory is replaced rather than moved inside its own new name.
  run mv -T "${live}" "${stash}"

  if ! run ln -s "${src}" "${live}"; then
    log_err "could not create the link for ${rel}; putting the original back"
    run mv -T "${stash}" "${live}"
    return 1
  fi

  run rm -rf "${stash}"
}

# Copy anything the live path has that the repo copy does not, so replacing the
# live path with a link never loses a file. --ignore-existing means the repo's
# version always wins where both sides have the file.
#
# Deliberately WITHOUT exclude.txt. The excluded files are the ones that matter
# most here -- a machine's monitors.lua, a theme's wallpapers, a token an
# application needs to keep working. Once ~/<rel> is a link, those files have
# nowhere else to live, so they move into the repo directory and .gitignore
# keeps them out of the history.
absorb_into_repo() {
  local rel="$1"
  local src="${DOTS_HOME}/${rel}"
  local live="${HOME}/${rel}"

  if [[ ! -d "${live}" ]]; then
    return 0
  fi

  if [[ -L "${live}" ]]; then
    return 0
  fi

  run rsync --archive --links --ignore-existing "${live}/" "${src}/"
}

# --- copy mode ---------------------------------------------------------------------

# What would change if this path were installed. Empty means the two sides
# already agree, so the path can be skipped entirely -- no copy, no backup.
pending_changes() {
  local rel="$1"
  local src="${DOTS_HOME}/${rel}"
  local dst="${HOME}/${rel}"

  if [[ ! -e "${dst}" ]]; then
    echo "new"
    return 0
  fi

  if [[ -d "${src}" ]]; then
    rsync $(rsync_flags_merge) --dry-run --itemize-changes "${src}/" "${dst}/"
  else
    rsync $(rsync_flags_merge) --dry-run --itemize-changes "${src}" "${dst}"
  fi
}

copy_path() {
  local rel="$1"
  local src="${DOTS_HOME}/${rel}"
  local dst="${HOME}/${rel}"

  if [[ ! -e "${src}" ]]; then
    log_skip "${rel} ${C_DIM}(not in the repo)${C_OFF}"
    return 0
  fi

  local changes
  changes="$(pending_changes "${rel}")"

  if [[ -z "${changes}" ]]; then
    log_skip "${rel} ${C_DIM}(already current)${C_OFF}"
    return 0
  fi

  back_up_path "${rel}"
  run mkdir -p "$(dirname "${dst}")"

  if [[ -d "${src}" ]]; then
    run rsync $(rsync_flags_merge) "${src}/" "${dst}/"
  else
    run rsync $(rsync_flags_merge) "${src}" "${dst}"
  fi

  log_ok "${rel}"
}

# --- entrypoint -----------------------------------------------------------------------

install_all() {
  local entry

  for entry in $(manifest_entries); do
    local mode="${entry%%:*}"
    local rel="${entry#*:}"

    if [[ "${mode}" == "link" ]]; then
      link_path "${rel}"
      continue
    fi

    copy_path "${rel}"
  done
}

install_all

if [[ -d "${BACKUP_DIR}" ]]; then
  log_info "replaced files were backed up to ${BACKUP_DIR}"
fi
