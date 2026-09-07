#!/bin/bash

# Record what is installed, in the forms the install steps can replay.
#
# Sourced by `dots pull`; provides capture_packages.

# Explicit repo packages, explicit AUR packages, and the smaller ecosystems that
# sit outside pacman. Everything lands in packages/ as a plain list, one name
# per line, so a human can read the diff.
capture_packages() {
  local out="${DOTS_ROOT}/packages"

  log_step "Capturing package lists"
  run mkdir -p "${out}"

  capture_pacman "${out}"
  capture_extras "${out}"
  capture_flatpak "${out}"
  capture_uv_tools "${out}"
  capture_npm_globals "${out}"
  capture_groups "${out}"
  capture_vendored_git_origins "${out}"
}

# exclude.txt keeps nested .git directories out of the repo, so a vendored tree
# arrives on the next machine as plain files with no idea where it came from.
# Record the remotes here instead, so re-cloning one for its update path is a
# lookup rather than an archaeology exercise.
capture_vendored_git_origins() {
  local out="$1"

  if [[ "${DOTS_DRY_RUN}" == "1" ]]; then
    log_skip "packages/vendored-git-origins.txt (dry run)"
    return 0
  fi

  local target="${out}/vendored-git-origins.txt"

  cat > "${target}" <<'HEADER'
# Vendored trees that are a git checkout on this machine, and where they came
# from. The repo carries their files, not their history. "(no remote)" means the
# tree is local work with nothing upstream to re-clone.
HEADER

  local rel
  for rel in $(manifest_paths); do
    record_git_origins_under "${HOME}/${rel}" "${target}"
  done

  log_ok "packages/vendored-git-origins.txt ($(grep -cv '^#' "${target}") checkouts)"
}

record_git_origins_under() {
  local root="$1"
  local target="$2"

  if [[ ! -d "${root}" ]]; then
    return 0
  fi

  local git_dir
  for git_dir in $(find "${root}" -maxdepth 4 -type d -name .git 2>/dev/null); do
    local checkout
    checkout="$(dirname "${git_dir}")"

    local remote
    remote="$(git -C "${checkout}" remote get-url origin 2>/dev/null)"

    if [[ -z "${remote}" ]]; then
      remote="(no remote)"
    fi

    echo "${checkout#${HOME}/}	${remote}" >> "${target}"
  done
}

# -Qqen is "explicitly installed, native (a repo has it)"; -Qqem is the same for
# foreign packages, which on this machine means the AUR.
capture_pacman() {
  local out="$1"

  if ! have_cmd pacman; then
    log_skip "pacman is not on this machine"
    return 0
  fi

  if [[ "${DOTS_DRY_RUN}" == "1" ]]; then
    log_skip "packages/pacman.txt, packages/aur.txt (dry run)"
    return 0
  fi

  pacman -Qqen | sort > "${out}/pacman.txt"
  pacman -Qqem | sort > "${out}/aur.txt"

  log_ok "packages/pacman.txt ($(wc -l < "${out}/pacman.txt") packages)"
  log_ok "packages/aur.txt ($(wc -l < "${out}/aur.txt") packages)"
}

# Everything explicitly installed that a stock Omarchy install does not already
# bring. Documentation only -- the install step replays the full lists, since a
# package already present is a no-op and Omarchy's own baseline shifts between
# releases.
capture_extras() {
  local out="$1"
  local baseline="/usr/share/omarchy/install"

  if [[ ! -d "${baseline}" ]]; then
    log_skip "packages/extras.txt (no omarchy baseline to compare against)"
    return 0
  fi

  if [[ "${DOTS_DRY_RUN}" == "1" ]]; then
    log_skip "packages/extras.txt (dry run)"
    return 0
  fi

  cat "${baseline}"/omarchy-*.packages \
    | grep -vE '^[[:space:]]*(#|$)' \
    | tr -d ' ' \
    | sort -u > "${out}/.baseline.tmp"

  cat "${out}/pacman.txt" "${out}/aur.txt" | sort -u > "${out}/.explicit.tmp"

  comm -23 "${out}/.explicit.tmp" "${out}/.baseline.tmp" > "${out}/extras.txt"
  rm -f "${out}/.baseline.tmp" "${out}/.explicit.tmp"

  log_ok "packages/extras.txt ($(wc -l < "${out}/extras.txt") beyond the omarchy baseline)"
}

capture_flatpak() {
  local out="$1"

  if ! have_cmd flatpak; then
    log_skip "flatpak is not on this machine"
    return 0
  fi

  if [[ "${DOTS_DRY_RUN}" == "1" ]]; then
    log_skip "packages/flatpak.txt (dry run)"
    return 0
  fi

  flatpak list --app --columns=application | sort > "${out}/flatpak.txt"
  log_ok "packages/flatpak.txt ($(wc -l < "${out}/flatpak.txt") apps)"
}

# `uv tool list` prints one line per tool ("gtasks-tui v0.1.0") followed by one
# line per entry point it installed ("- gtasks"). Only the tool lines are
# wanted, and an entry-point line starts with a dash rather than whitespace, so
# it has to be filtered by its dash and not by indentation.
capture_uv_tools() {
  local out="$1"

  if ! have_cmd uv; then
    log_skip "uv is not on this machine"
    return 0
  fi

  if [[ "${DOTS_DRY_RUN}" == "1" ]]; then
    log_skip "packages/uv-tools.txt (dry run)"
    return 0
  fi

  uv tool list 2>/dev/null | grep -vE '^([[:space:]]|-)' | cut -d' ' -f1 | sort > "${out}/uv-tools.txt"
  log_ok "packages/uv-tools.txt ($(wc -l < "${out}/uv-tools.txt") tools)"
}

capture_npm_globals() {
  local out="$1"

  if ! have_cmd npm; then
    log_skip "npm is not on this machine"
    return 0
  fi

  if [[ "${DOTS_DRY_RUN}" == "1" ]]; then
    log_skip "packages/npm-global.txt (dry run)"
    return 0
  fi

  npm ls -g --depth=0 --json 2>/dev/null \
    | jq -r '.dependencies | keys[]' \
    | grep -v '^npm$' \
    | sort > "${out}/npm-global.txt"

  log_ok "packages/npm-global.txt ($(wc -l < "${out}/npm-global.txt") packages)"
}

# Supplementary groups. Missing membership is the usual cause of "it worked on
# the old machine": kanata needs uinput, docker needs docker, and so on.
capture_groups() {
  local out="$1"

  if [[ "${DOTS_DRY_RUN}" == "1" ]]; then
    log_skip "packages/groups.txt (dry run)"
    return 0
  fi

  id -nG | tr ' ' '\n' | grep -v "^${USER}\$" | sort > "${out}/groups.txt"
  log_ok "packages/groups.txt ($(wc -l < "${out}/groups.txt") groups)"
}
