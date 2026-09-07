#!/bin/bash

# Re-clone the upstream trees this repo carries files for but not history.
#
# Omarchy themes and shell plugins are git checkouts. exclude.txt keeps their
# .git out of the repo (a nested checkout would come back empty on the next
# clone) and keeps theme wallpapers out too, since they are ~90 MB of upstream
# PNG. Cloning them here puts both back; step 30 then overlays whatever this
# repo actually tracks on top, so local edits win.
#
# Only missing directories are cloned. An existing one is left alone -- it may
# hold local work.
#
# Run through the entrypoint: ./dots install 25

set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "${HERE}/lib/common.sh"

ORIGINS="${HERE}/packages/vendored-git-origins.txt"

clone_missing() {
  if [[ ! -f "${ORIGINS}" ]]; then
    log_skip "packages/vendored-git-origins.txt does not exist; run ./dots pull first"
    return 0
  fi

  require_cmd git

  local line
  while IFS=$'\t' read -r rel remote; do
    if [[ "${rel}" =~ ^[[:space:]]*# ]]; then
      continue
    fi
    if [[ -z "${rel}" ]]; then
      continue
    fi
    clone_one "${rel}" "${remote}"
  done < "${ORIGINS}"
}

clone_one() {
  local rel="$1"
  local remote="$2"
  local dst="${HOME}/${rel}"

  if [[ "${remote}" == "(no remote)" ]]; then
    log_skip "${rel} ${C_DIM}(local work, nothing to clone)${C_OFF}"
    return 0
  fi

  if [[ -d "${dst}" ]]; then
    log_skip "${rel} ${C_DIM}(already present)${C_OFF}"
    return 0
  fi

  log_info "cloning ${remote}"
  run mkdir -p "$(dirname "${dst}")"

  if run git clone --depth 1 "${remote}" "${dst}"; then
    log_ok "${rel}"
  else
    log_warn "could not clone ${remote}; ${rel} will be whatever this repo tracks"
  fi
}

clone_missing
