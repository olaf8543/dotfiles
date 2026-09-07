#!/bin/bash

# The handful of tools every later step assumes. A fresh Omarchy has most of
# them; this step exists so a missing one fails here with a clear message
# instead of halfway through a package install.
#
# Run through the entrypoint: ./dots install 00

set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "${HERE}/lib/common.sh"

REQUIRED_PACKAGES="rsync jq git base-devel cmake ninja go"

install_prereqs() {
  local missing=""
  local package

  for package in ${REQUIRED_PACKAGES}; do
    if pacman -Qq "${package}" > /dev/null 2>&1; then
      continue
    fi
    missing="${missing} ${package}"
  done

  if [[ -z "${missing}" ]]; then
    log_ok "every prerequisite is installed"
    return 0
  fi

  log_info "installing prerequisites:${missing}"
  run sudo pacman -S --needed --noconfirm ${missing}
}

install_prereqs
