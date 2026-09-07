#!/bin/bash

# Pin quickshell to Arch's package, never the AUR's quickshell-git.
#
# quickshell-git 0.3.0.r20.g28771c7 is OLDER than 0.3.1 despite the name, and it
# crashes session lock on sleep, wake and DPMS: Hyprland is left holding an
# orphaned ext-session-lock, which shows as a black screen with no password
# prompt and needs a hard reboot. Upstream fixed it in 0.3.1.
#
# The AUR caelestia-shell package names quickshell-git as a hard dependency, so
# installing it in step 10 drags the broken build back in. -Rdd removes it
# without touching that dependency edge; the Caelestia QML plugin links only
# against Qt, so the quickshell build genuinely does not matter to it and the
# unsatisfied dependency is harmless.
#
# Run through the entrypoint: ./dots install 20

set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "${HERE}/lib/common.sh"

REQUIRED_VERSION="0.3.1"

remove_quickshell_git() {
  if ! pacman -Q quickshell-git > /dev/null 2>&1; then
    log_ok "quickshell-git is not installed"
    return 0
  fi

  log_info "removing quickshell-git (older than ${REQUIRED_VERSION}, breaks session lock)"
  run sudo pacman -Rdd --noconfirm quickshell-git
}

install_quickshell() {
  if pacman -Q quickshell > /dev/null 2>&1; then
    log_ok "quickshell $(pacman -Q quickshell | awk '{print $2}')"
    return 0
  fi

  log_info "installing quickshell from the repos"
  run sudo pacman -S --needed --noconfirm quickshell
}

verify_version() {
  if [[ "${DOTS_DRY_RUN}" == "1" ]]; then
    return 0
  fi

  local version
  version="$(quickshell --version | awk '{print $2}')"

  local oldest
  oldest="$(printf '%s\n%s\n' "${version}" "${REQUIRED_VERSION}" | sort -V | head -1)"

  if [[ "${oldest}" != "${REQUIRED_VERSION}" ]]; then
    die "quickshell ${version} is older than ${REQUIRED_VERSION}; session lock will strand on sleep"
  fi

  log_ok "quickshell ${version} is new enough"
}

remove_quickshell_git
install_quickshell
verify_version
