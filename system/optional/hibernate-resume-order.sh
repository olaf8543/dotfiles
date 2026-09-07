#!/bin/bash

# Make hibernation resume. NOT part of `dots install` -- run it by hand, and
# only if you want hibernation back.
#
# The problem: /etc/mkinitcpio.conf is overridden by
# /etc/mkinitcpio.conf.d/omarchy_hooks.conf, and omarchy_resume.conf then does
# `HOOKS+=(resume)`, which lands `resume` at the very end of the list -- after
# `filesystems`. By then the root filesystem is already mounted and the
# hibernation image is never read back, so the machine boots cold with
# `PM: Image not found (code -22)` in the kernel log and the whole session gone.
#
# `resume` has to run AFTER `encrypt` (the swapfile lives on the LUKS-mapped
# btrfs root) and BEFORE `filesystems`. This drop-in reorders it there. The
# `zz_` prefix makes it the last drop-in read, so it sees the final list.
#
# Rebuilds the initramfs, so reboot afterwards.
#
# Run from the repo root: ./system/optional/hibernate-resume-order.sh

set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
source "${HERE}/lib/common.sh"

write_dropin() {
  log_info "writing /etc/mkinitcpio.conf.d/zz_resume_order.conf"

  if [[ "${DOTS_DRY_RUN}" == "1" ]]; then
    log_skip "dry run"
    return 0
  fi

  sudo tee /etc/mkinitcpio.conf.d/zz_resume_order.conf > /dev/null <<'CONF'
# omarchy_resume.conf appends `resume` after `filesystems`, where it can no
# longer restore a hibernation image: the root filesystem is already mounted by
# then. Move it after `encrypt` and before `filesystems`.
_hooks=()
for _hook in "${HOOKS[@]}"; do
  [[ $_hook == resume ]] && continue
  [[ $_hook == filesystems ]] && _hooks+=(resume)
  _hooks+=("$_hook")
done
HOOKS=("${_hooks[@]}")
unset _hooks _hook
CONF

  log_ok "drop-in written"
}

rebuild_initramfs() {
  log_info "rebuilding the initramfs"
  run sudo mkinitcpio -P
}

report_verification() {
  log_step "Verify, then reboot"
  cat >&2 <<'NOTES'
  The hook list should now read `... encrypt resume filesystems ...`:

      sudo lsinitcpio -a /boot/initramfs-linux.img

  And the resume offset in /proc/cmdline must still match the swapfile:

      sudo btrfs inspect-internal map-swapfile -r /swap/swapfile
      cat /proc/cmdline
NOTES
}

write_dropin
rebuild_initramfs
report_verification
