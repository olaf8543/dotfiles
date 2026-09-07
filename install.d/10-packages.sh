#!/bin/bash

# Install the pacman, AUR and flatpak packages the captured lists name. A
# package already present is skipped, so this step is safe to re-run after an
# omarchy update.
#
# The language toolchains and their global packages are NOT here. uv and npm do
# not exist yet at this point on a fresh machine -- npm arrives through mise,
# which needs ~/.config/mise linked by step 30 first. They live in
# install.d/45-toolchains.sh, which runs after the files land.
#
# Run through the entrypoint: ./dots install 10

set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "${HERE}/lib/common.sh"

PACKAGES="${HERE}/packages"

# yay is what omarchy ships; paru is the common alternative. Both take the same
# `-S --needed --noconfirm` arguments for this purpose.
find_aur_helper() {
  if have_cmd yay; then
    echo "yay"
    return 0
  fi
  if have_cmd paru; then
    echo "paru"
    return 0
  fi
  echo ""
}

# The names in `list` that pacman does not already have.
missing_packages() {
  local list="$1"
  local package

  for package in $(cat "${list}"); do
    if pacman -Qq "${package}" > /dev/null 2>&1; then
      continue
    fi
    echo "${package}"
  done
}

install_repo_packages() {
  local list="${PACKAGES}/pacman.txt"

  if [[ ! -f "${list}" ]]; then
    log_skip "packages/pacman.txt does not exist; run ./dots pull first"
    return 0
  fi

  local missing
  missing="$(missing_packages "${list}")"

  if [[ -z "${missing}" ]]; then
    log_ok "every repo package is already installed"
    return 0
  fi

  log_info "installing $(echo "${missing}" | wc -l) repo package(s)"
  run sudo pacman -S --needed --noconfirm ${missing}
}

install_aur_packages() {
  local list="${PACKAGES}/aur.txt"

  if [[ ! -f "${list}" ]]; then
    log_skip "packages/aur.txt does not exist; run ./dots pull first"
    return 0
  fi

  local missing
  missing="$(missing_packages "${list}")"

  if [[ -z "${missing}" ]]; then
    log_ok "every AUR package is already installed"
    return 0
  fi

  local helper
  helper="$(find_aur_helper)"

  if [[ -z "${helper}" ]]; then
    log_err "no AUR helper (yay or paru) on PATH; these are missing:"
    echo "${missing}" >&2
    return 0
  fi

  log_info "installing $(echo "${missing}" | wc -l) AUR package(s) with ${helper}"
  run "${helper}" -S --needed --noconfirm ${missing}
}

install_flatpaks() {
  local list="${PACKAGES}/flatpak.txt"

  if [[ ! -s "${list:-/nonexistent}" ]]; then
    log_skip "no flatpaks to install"
    return 0
  fi

  require_cmd flatpak

  local app
  for app in $(cat "${list}"); do
    if flatpak info "${app}" > /dev/null 2>&1; then
      continue
    fi
    run flatpak install --noninteractive --assumeyes flathub "${app}"
  done

  log_ok "flatpaks"
}

install_repo_packages
install_aur_packages
install_flatpaks
