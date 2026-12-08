#!/bin/bash

# The parts of the setup that are not a file: which shell owns what.
#
# Caelestia draws the bar, notifications, OSD, dashboard, sidebar and session
# drawer; omarchy-shell keeps the menu, lock, idle, polkit, wallpaper and the
# panels. That split needs the omarchy bar hidden and two omarchy plugins
# disabled -- the plugin list is a tracked file, the bar is a toggle flag.
#
# Run through the entrypoint: ./dots install 50

set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "${HERE}/lib/common.sh"

hide_omarchy_bar() {
  if ! have_cmd omarchy; then
    log_skip "the omarchy CLI is not on PATH"
    return 0
  fi

  log_info "hiding the omarchy bar (caelestia draws it)"
  run omarchy toggle bar-off on
  log_ok "bar-off"
}

# rsync preserves modes, so these are already executable after step 30. Assert
# it anyway: a hook that is not executable is silently never run, and that shows
# up much later as "themes stopped retinting Qt apps".
make_scripts_executable() {
  local script

  for script in "${HOME}"/.config/omarchy/hooks/theme-set.d/*; do
    if [[ "${script}" == *.sample ]]; then
      continue
    fi
    run chmod +x "${script}"
  done

  local scripts=(
    caelestia-shell-omarchy
    omarchy-caelestia-scheme
    omarchy-caelestia-themes
    omarchy-qt-theme
    omarchy-ytm-theme
    omarchy-pear-theme
    omarchy-tuicr-theme
    gtasks-window
  )

  for script in "${scripts[@]}"; do
    local path="${HOME}/.local/bin/${script}"
    if [[ ! -f "${path}" ]]; then
      continue
    fi
    run chmod +x "${path}"
  done

  log_ok "hooks and launchers are executable"
}

# Caelestia's own colour schemes, installed as omarchy themes so they sit in
# the same theme menu as everything else and retint the terminal along with the
# shell. The generated directories are gitignored -- ~/.config/omarchy/themes
# is where upstream theme clones land, so nothing under it is tracked -- which
# makes this step the only thing that puts them on a new machine.
install_caelestia_themes() {
  local generator="${HOME}/.local/bin/omarchy-caelestia-themes"

  if [[ ! -x "${generator}" ]]; then
    log_skip "omarchy-caelestia-themes is not installed"
    return 0
  fi

  log_info "installing caelestia's schemes as omarchy themes"
  if run "${generator}"; then
    log_ok "caelestia themes"
  else
    log_warn "omarchy-caelestia-themes failed; run it by hand to see why"
  fi
}

# Render the active omarchy theme into every consumer once, so a freshly
# installed machine is themed before the first theme switch rather than after.
apply_theme_once() {
  local generators=(
    omarchy-caelestia-scheme
    omarchy-qt-theme
    omarchy-ytm-theme
    omarchy-pear-theme
    omarchy-tuicr-theme
  )

  local generator

  for generator in "${generators[@]}"; do
    local path="${HOME}/.local/bin/${generator}"

    if [[ ! -x "${path}" ]]; then
      log_skip "${generator} is not installed"
      continue
    fi

    log_info "running ${generator}"
    if run "${path}"; then
      log_ok "${generator}"
    else
      log_warn "${generator} failed; it will run again on the next theme switch"
    fi
  done
}

restart_shells() {
  if have_cmd omarchy; then
    log_info "restarting omarchy-shell"
    run omarchy restart shell
  fi

  local launcher="${HOME}/.local/bin/caelestia-shell-omarchy"

  if [[ ! -x "${launcher}" ]]; then
    log_skip "caelestia-shell-omarchy is not installed"
    return 0
  fi

  if pgrep -f "^qs -p ${HOME}/shell" > /dev/null; then
    log_info "restarting the caelestia shell"
    run pkill -f "^qs -p ${HOME}/shell"
  fi

  # --fork is what makes this return. The launcher ends in `exec qs ...`, a
  # process that runs for the life of the session, so a plain `setsid` would
  # block this step forever. --fork detaches and comes straight back; the
  # redirects keep the new session from holding this terminal open.
  log_info "starting the caelestia shell"
  run setsid --fork "${launcher}" < /dev/null > /dev/null 2>&1

  if wait_for_shell; then
    log_ok "caelestia shell"
    return 0
  fi

  log_warn "the caelestia shell did not come up; check journalctl --user -t caelestia-shell"
}

# The launcher returns before the shell has registered, so poll rather than
# assume. Ten seconds is far longer than a healthy start takes.
wait_for_shell() {
  if [[ "${DOTS_DRY_RUN}" == "1" ]]; then
    return 0
  fi

  local attempt
  for attempt in $(seq 1 20); do
    if pgrep -f "^qs -p ${HOME}/shell" > /dev/null; then
      return 0
    fi
    sleep 0.5
  done

  return 1
}

# Hyprland watches ~/.config/hypr and reloads on its own, but a reload that
# lands while step 30 is swapping the directory for a symlink sees a config that
# is not there and leaves a config-error overlay up. Reloading once at the end,
# against the finished config, clears it.
reload_hyprland() {
  if ! have_cmd hyprctl; then
    log_skip "hyprctl is not on PATH"
    return 0
  fi

  if ! hyprctl version > /dev/null 2>&1; then
    log_skip "hyprland is not running"
    return 0
  fi

  run hyprctl reload

  local errors
  errors="$(hyprctl configerrors 2>/dev/null)"

  if [[ -n "${errors}" ]]; then
    log_warn "hyprland reports config errors:"
    echo "${errors}" >&2
    return 0
  fi

  log_ok "hyprland reloaded, no config errors"
}

hide_omarchy_bar
make_scripts_executable
install_caelestia_themes
apply_theme_once
reload_hyprland
restart_shells
