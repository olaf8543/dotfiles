#!/bin/bash

# The root-owned half: /etc files a package does not own, and the group
# membership those files depend on. This is the only step that needs sudo.
#
# Run through the entrypoint: ./dots install 60

set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "${HERE}/lib/common.sh"

SYSTEM_ROOT="${HERE}/system/root"
SYSTEM_MANIFEST="${HERE}/system/manifest.txt"

INITRAMFS_NEEDS_REBUILD=0
UDEV_NEEDS_RELOAD=0

install_system_files() {
  if [[ ! -f "${SYSTEM_MANIFEST}" ]]; then
    log_skip "system/manifest.txt does not exist"
    return 0
  fi

  local path
  for path in $(grep -vE '^[[:space:]]*(#|$)' "${SYSTEM_MANIFEST}"); do
    install_system_path "${path}"
  done
}

install_system_path() {
  local path="$1"
  local src="${SYSTEM_ROOT}${path}"

  if [[ ! -f "${src}" ]]; then
    log_skip "${path} ${C_DIM}(not in the repo)${C_OFF}"
    return 0
  fi

  if [[ -f "${path}" ]]; then
    if cmp --silent "${src}" "${path}"; then
      log_skip "${path} ${C_DIM}(already current)${C_OFF}"
      return 0
    fi
  fi

  run sudo install -D --mode=0644 --owner=root --group=root "${src}" "${path}"
  log_ok "${path}"

  if [[ "${path}" == /etc/mkinitcpio.conf.d/* ]]; then
    INITRAMFS_NEEDS_REBUILD=1
  fi

  if [[ "${path}" == /etc/udev/rules.d/* ]]; then
    UDEV_NEEDS_RELOAD=1
  fi
}

# A group named in packages/groups.txt but absent from this user is why a
# freshly restored machine cannot reach /dev/uinput, the docker socket or a
# libvirt session.
join_groups() {
  local list="${HERE}/packages/groups.txt"

  if [[ ! -f "${list}" ]]; then
    log_skip "packages/groups.txt does not exist; run ./dots pull first"
    return 0
  fi

  local joined=0
  local group

  for group in $(cat "${list}"); do
    if id -nG | tr ' ' '\n' | grep -qx "${group}"; then
      continue
    fi

    if ! getent group "${group}" > /dev/null; then
      log_warn "group ${group} does not exist on this machine; skipped"
      continue
    fi

    run sudo usermod --append --groups "${group}" "${USER}"
    log_ok "joined ${group}"
    joined=1
  done

  if [[ ${joined} -eq 1 ]]; then
    log_warn "log out and back in for the new group membership to take effect"
  fi
}

reload_udev() {
  if [[ ${UDEV_NEEDS_RELOAD} -eq 0 ]]; then
    return 0
  fi

  run sudo udevadm control --reload-rules
  run sudo udevadm trigger
  log_ok "udev rules reloaded"
}

rebuild_initramfs() {
  if [[ ${INITRAMFS_NEEDS_REBUILD} -eq 0 ]]; then
    return 0
  fi

  log_info "rebuilding the initramfs"
  run sudo mkinitcpio -P
  log_warn "reboot for the new initramfs to take effect"
}

install_system_files
join_groups
reload_udev
rebuild_initramfs
