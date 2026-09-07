#!/bin/bash

# Copy the root-owned files listed in system/manifest.txt into the repo.
#
# Sourced by `dots pull`; provides capture_system. Reading /etc needs no
# privilege for these files, so pull stays sudo-free; only install.d/60-system.sh
# escalates.

capture_system() {
  local list="${DOTS_ROOT}/system/manifest.txt"
  local out="${DOTS_ROOT}/system/root"

  log_step "Capturing root-owned files"

  if [[ ! -f "${list}" ]]; then
    log_skip "system/manifest.txt does not exist"
    return 0
  fi

  local path
  for path in $(grep -vE '^[[:space:]]*(#|$)' "${list}"); do
    capture_system_path "${path}" "${out}"
  done
}

capture_system_path() {
  local path="$1"
  local out="$2"
  local dst="${out}${path}"

  if [[ ! -e "${path}" ]]; then
    log_skip "${path} ${C_DIM}(not on this machine)${C_OFF}"
    return 0
  fi

  if [[ ! -r "${path}" ]]; then
    log_warn "${path} is not readable without sudo; skipped"
    return 0
  fi

  run mkdir -p "$(dirname "${dst}")"
  run cp --preserve=mode "${path}" "${dst}"
  log_ok "${path}"
}
