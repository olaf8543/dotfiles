#!/bin/bash

# Check the invariants this desktop depends on -- the things that are not a
# file, so `dots install` cannot simply copy them into place, and that break
# quietly when they drift.
#
# Sourced by `dots doctor`; provides run_doctor.

DOCTOR_FAILURES=0

doctor_pass() {
  log_ok "$*"
}

doctor_fail() {
  DOCTOR_FAILURES=$((DOCTOR_FAILURES + 1))
  log_err "$*"
}

run_doctor() {
  log_step "Checking this machine"

  check_links
  check_quickshell_version
  check_shell_running
  check_shell_plugin_built
  check_gmessagesd_built
  check_theme_hooks
  check_omarchy_wiring
  check_groups
  check_hibernate_resume_order

  log_step "Result"

  if [[ ${DOCTOR_FAILURES} -eq 0 ]]; then
    log_ok "everything checks out"
    return 0
  fi

  log_err "${DOCTOR_FAILURES} check(s) failed"
  return 1
}

# Every link-mode path should be a symlink into this repo. One that is a real
# file instead is drift: edits to it are invisible to the repo, and the next
# machine gets whatever the repo last saw.
check_links() {
  local unlinked=""
  local entry

  for entry in $(manifest_entries); do
    local mode="${entry%%:*}"
    local rel="${entry#*:}"

    if [[ "${mode}" != "link" ]]; then
      continue
    fi

    if [[ ! -e "${HOME}/${rel}" ]]; then
      continue
    fi

    if is_linked "${rel}"; then
      continue
    fi

    unlinked="${unlinked} ${rel}"
  done

  if [[ -z "${unlinked}" ]]; then
    doctor_pass "every link-mode path is linked into the repo"
    return 0
  fi

  doctor_fail "not linked:${unlinked}"
  log_warn "run ./dots install 30 to link them"
}

# quickshell-git 0.3.0.r20 leaves an orphaned ext-session-lock on every sleep,
# wake and DPMS -- a black screen with no password prompt, recoverable only by a
# hard reboot. Arch's `quickshell` >= 0.3.1 has the fix. The AUR caelestia-shell
# package names quickshell-git as a hard dependency and will try to pull it back
# in; refuse it, or reinstall `quickshell` afterwards.
check_quickshell_version() {
  local required="0.3.1"

  if ! have_cmd quickshell; then
    doctor_fail "quickshell is not installed"
    return 0
  fi

  if pacman -Q quickshell-git > /dev/null 2>&1; then
    doctor_fail "quickshell-git is installed; it breaks session lock. See install.d/20-quickshell-pin.sh"
    return 0
  fi

  local version
  version="$(quickshell --version | awk '{print $2}')"

  local oldest
  oldest="$(printf '%s\n%s\n' "${version}" "${required}" | sort -V | head -1)"

  if [[ "${oldest}" != "${required}" ]]; then
    doctor_fail "quickshell ${version} is older than ${required}; session lock will strand on sleep"
    return 0
  fi

  doctor_pass "quickshell ${version}"
}

check_shell_running() {
  if pgrep -f "^qs -p ${HOME}/shell" > /dev/null; then
    doctor_pass "the caelestia shell is running"
    return 0
  fi

  doctor_fail "the caelestia shell is not running; start it with ~/.local/bin/caelestia-shell-omarchy"
}

# The C++ Caelestia QML plugin. Without it the shell starts and then fails to
# resolve half its imports.
check_shell_plugin_built() {
  if [[ -d "${HOME}/shell/build/qml" ]]; then
    doctor_pass "the shell's QML plugin is built"
    return 0
  fi

  doctor_fail "~/shell/build/qml is missing; run ./dots install 40"
}

check_gmessagesd_built() {
  local binary="${HOME}/shell/ign/gmessagesd/gmessagesd"

  if [[ -x "${binary}" ]]; then
    doctor_pass "gmessagesd is built"
    return 0
  fi

  doctor_fail "${binary} is missing; run ./dots install 40"
}

# Each hook retints one family of applications when the omarchy theme changes.
# A hook that is not executable is silently never run.
check_theme_hooks() {
  local hooks_dir="${HOME}/.config/omarchy/hooks/theme-set.d"
  local hook

  for hook in caelestia-scheme-hook qt-theme.sh ytm-theme pear-theme tuicr-theme; do
    if [[ ! -f "${hooks_dir}/${hook}" ]]; then
      doctor_fail "theme hook ${hook} is missing"
      continue
    fi

    if [[ ! -x "${hooks_dir}/${hook}" ]]; then
      doctor_fail "theme hook ${hook} is not executable"
      continue
    fi

    doctor_pass "theme hook ${hook}"
  done
}

# The two halves of "caelestia owns these, omarchy does not": the omarchy bar is
# hidden by a toggle flag, and its notification and OSD plugins are disabled in
# shell.json.
check_omarchy_wiring() {
  local toggle="${HOME}/.local/state/omarchy/toggles/bar-off"

  if [[ -e "${toggle}" ]]; then
    doctor_pass "the omarchy bar is toggled off"
  else
    doctor_fail "the omarchy bar is visible; run: omarchy toggle bar-off on"
  fi

  local config="${HOME}/.config/omarchy/shell.json"

  if [[ ! -f "${config}" ]]; then
    doctor_fail "${config} is missing"
    return 0
  fi

  local plugin
  for plugin in omarchy.notifications omarchy.osd; do
    local found
    found="$(jq -r --arg p "${plugin}" '.disabledPlugins | index($p) // "no"' "${config}")"

    if [[ "${found}" == "no" ]]; then
      doctor_fail "${plugin} is still enabled; caelestia and omarchy will both draw it"
      continue
    fi

    doctor_pass "${plugin} is disabled"
  done
}

check_groups() {
  local list="${DOTS_ROOT}/packages/groups.txt"

  if [[ ! -f "${list}" ]]; then
    log_skip "packages/groups.txt does not exist yet; run ./dots pull"
    return 0
  fi

  local missing=""
  local group

  for group in $(cat "${list}"); do
    if id -nG | tr ' ' '\n' | grep -qx "${group}"; then
      continue
    fi
    missing="${missing} ${group}"
  done

  if [[ -z "${missing}" ]]; then
    doctor_pass "group membership matches the repo"
    return 0
  fi

  doctor_fail "not a member of:${missing} -- run ./dots install 60, then log out and back in"
}

# Informational. Hibernation on this hardware does not resume when `resume`
# lands after `filesystems` in the initramfs hook list, which is where
# omarchy_resume.conf puts it. system/optional/hibernate-resume-order.sh fixes
# the ordering; it is deliberately not part of `dots install`.
check_hibernate_resume_order() {
  if [[ ! -f /etc/mkinitcpio.conf.d/omarchy_resume.conf ]]; then
    return 0
  fi

  if [[ -f /etc/mkinitcpio.conf.d/zz_resume_order.conf ]]; then
    doctor_pass "the hibernate resume-hook ordering fix is installed"
    return 0
  fi

  log_warn "hibernation will not resume (resume hook is ordered after filesystems)"
  log_warn "fix, if you want hibernation: ./system/optional/hibernate-resume-order.sh"
}
