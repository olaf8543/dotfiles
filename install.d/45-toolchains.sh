#!/bin/bash

# The language toolchains, and the global packages installed through them.
#
# This runs AFTER step 30 for a reason. On a fresh machine there is no npm until
# mise installs node, and mise does not know which versions to install until
# ~/.config/mise/config.toml is linked into place. Putting these in step 10,
# with the pacman packages, means uv and npm are simply absent and every tool
# quietly does not get installed -- which is how a restored machine ends up
# missing gtasks and the agent CLIs.
#
# Run through the entrypoint: ./dots install 45

set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "${HERE}/lib/common.sh"

PACKAGES="${HERE}/packages"

# uv and mise are the two toolchain managers everything else hangs off. Both are
# packaged, so install them by name rather than through a piped installer
# script: `pacman -Qq` is the only "is it there" check needed, and an update
# comes with the rest of the system.
install_toolchain_managers() {
  local missing=""
  local package

  for package in uv mise-bin; do
    if pacman -Qq "${package}" > /dev/null 2>&1; then
      continue
    fi
    missing="${missing} ${package}"
  done

  if [[ -z "${missing}" ]]; then
    log_ok "uv and mise are installed"
    return 0
  fi

  log_info "installing toolchain managers:${missing}"
  run sudo pacman -S --needed --noconfirm ${missing}
}

# ~/.config/mise/config.toml names the tools and versions: node, python, go, gh
# and the agent CLIs the ~/.local/bin wrappers shell out to. Without this the
# wrappers are dead and npm does not exist.
install_mise_tools() {
  if ! have_cmd mise; then
    log_skip "mise is not on PATH"
    return 0
  fi

  if [[ ! -f "${HOME}/.config/mise/config.toml" ]]; then
    log_skip "~/.config/mise/config.toml is not in place yet; run ./dots install 30"
    return 0
  fi

  log_info "installing the mise toolchains (this pulls node, python, go and the agent CLIs)"
  run mise install --yes
  log_ok "mise toolchains"
}

install_uv_tools() {
  local list="${PACKAGES}/uv-tools.txt"

  if [[ ! -s "${list}" ]]; then
    log_skip "no uv tools to install"
    return 0
  fi

  if ! have_cmd uv; then
    log_warn "uv is not on PATH; skipping its tools"
    return 0
  fi

  local installed
  installed="$(uv tool list 2>/dev/null | grep -vE '^([[:space:]]|-)' | cut -d' ' -f1)"

  local tool
  for tool in $(cat "${list}"); do
    if echo "${installed}" | grep -qx "${tool}"; then
      log_skip "${tool} ${C_DIM}(already installed)${C_OFF}"
      continue
    fi

    run uv tool install --quiet "${tool}"
    log_ok "${tool}"
  done
}

install_npm_globals() {
  local list="${PACKAGES}/npm-global.txt"

  if [[ ! -s "${list}" ]]; then
    log_skip "no global npm packages to install"
    return 0
  fi

  if ! have_cmd npm; then
    log_warn "npm is not on PATH; skipping its global packages"
    return 0
  fi

  local installed
  installed="$(npm ls -g --depth=0 --json 2>/dev/null | jq -r '.dependencies | keys[]')"

  local package
  for package in $(cat "${list}"); do
    if echo "${installed}" | grep -qx "${package}"; then
      log_skip "${package} ${C_DIM}(already installed)${C_OFF}"
      continue
    fi

    run npm install -g "${package}"
    log_ok "${package}"
  done
}

install_toolchain_managers
install_mise_tools
install_uv_tools
install_npm_globals
