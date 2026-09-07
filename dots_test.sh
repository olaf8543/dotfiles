#!/bin/bash

# Smoke test for ./dots. Runs entirely inside a temporary directory with a fake
# $HOME, so it never reads or writes the real machine and never calls pacman,
# sudo or systemd.
#
# Run from the repo root: ./dots_test.sh

set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

FAILURES=0
WORK=""

setup() {
  WORK="$(mktemp -d)"
  trap teardown EXIT

  # A repo with the real scripts but a manifest small enough to reason about.
  mkdir -p "${WORK}/repo/lib" "${WORK}/repo/install.d" "${WORK}/repo/home"
  cp "${HERE}/dots" "${WORK}/repo/"
  cp "${HERE}/lib/"*.sh "${WORK}/repo/lib/"
  cp "${HERE}/install.d/30-files.sh" "${WORK}/repo/install.d/"
  cp "${HERE}/exclude.txt" "${WORK}/repo/"

  cat > "${WORK}/repo/manifest.txt" <<'MANIFEST'
copy  .config/demo
copy  .demorc
link  .config/linked
MANIFEST

  # A fake home holding one tracked directory, one tracked file, and one file
  # exclude.txt must keep out of the repo.
  mkdir -p "${WORK}/home/.config/demo/nested"
  echo "alpha" > "${WORK}/home/.config/demo/one.conf"
  echo "beta" > "${WORK}/home/.config/demo/nested/two.conf"
  echo "stale" > "${WORK}/home/.config/demo/one.conf.bak.123"
  echo "rc" > "${WORK}/home/.demorc"

  # A link-mode directory, still a real directory before the first install.
  mkdir -p "${WORK}/home/.config/linked"
  echo "linked-content" > "${WORK}/home/.config/linked/three.conf"
}

teardown() {
  if [[ -n "${WORK}" ]]; then
    rm -rf "${WORK}"
  fi
}

# Run ./dots inside the sandbox, with the fake home and no real backups.
dots() {
  env HOME="${WORK}/home" \
    DOTS_BACKUP_ROOT="${WORK}/backups" \
    bash "${WORK}/repo/dots" "$@" 2>/dev/null
}

check() {
  local description="$1"
  local expected="$2"
  local actual="$3"

  if [[ "${expected}" == "${actual}" ]]; then
    echo "  ok   ${description}"
    return 0
  fi

  echo "  FAIL ${description}" >&2
  echo "       expected: ${expected}" >&2
  echo "       actual:   ${actual}" >&2
  FAILURES=$((FAILURES + 1))
}

test_pull_copies_tracked_paths() {
  echo "pull copies tracked paths"
  dots pull .config/demo .demorc

  check "directory entry" "beta" "$(cat "${WORK}/repo/home/.config/demo/nested/two.conf")"
  check "file entry" "rc" "$(cat "${WORK}/repo/home/.demorc")"
}

test_pull_honours_excludes() {
  echo "pull honours exclude.txt"

  local present="no"
  if [[ -e "${WORK}/repo/home/.config/demo/one.conf.bak.123" ]]; then
    present="yes"
  fi

  check "*.bak.* stays out of the repo" "no" "${present}"

  # And the live file must survive: --delete-excluded prunes the repo, never
  # the machine the files were read from.
  local live="no"
  if [[ -e "${WORK}/home/.config/demo/one.conf.bak.123" ]]; then
    live="yes"
  fi

  check "*.bak.* survives on the live side" "yes" "${live}"
}

test_status_is_clean_after_pull() {
  echo "status reports no drift for a just-pulled copy path"

  local output
  output="$(env HOME="${WORK}/home" bash "${WORK}/repo/dots" status 2>&1)"

  local drifted="no"
  if echo "${output}" | grep -qE '\.config/demo|\.demorc'; then
    drifted="yes"
  fi

  check "the copied paths are quiet" "no" "${drifted}"
}

test_status_flags_an_unlinked_path() {
  echo "status flags a link-mode path that is not linked yet"

  local output
  output="$(env HOME="${WORK}/home" bash "${WORK}/repo/dots" status 2>&1)"

  local flagged="no"
  if echo "${output}" | grep -q ".config/linked"; then
    flagged="yes"
  fi

  check "unlinked path reported" "yes" "${flagged}"
}

test_status_sees_drift() {
  echo "status sees a changed file"
  echo "changed" > "${WORK}/home/.demorc"

  local output
  output="$(env HOME="${WORK}/home" bash "${WORK}/repo/dots" status 2>&1)"

  local seen="no"
  if echo "${output}" | grep -q ".demorc"; then
    seen="yes"
  fi

  check "drift reported" "yes" "${seen}"
}

test_install_restores_from_the_repo() {
  echo "install restores a deleted file from the repo"
  rm -rf "${WORK}/home/.config/demo"

  dots install 30

  check "directory restored" "beta" "$(cat "${WORK}/home/.config/demo/nested/two.conf")"
}

test_install_backs_up_what_it_replaces() {
  echo "install backs up what it replaces"
  echo "local-edit" > "${WORK}/home/.demorc"

  dots install 30

  local found
  found="$(find "${WORK}/backups" -name .demorc -print -quit)"

  check "backup written" "local-edit" "$(cat "${found}")"
  check "repo copy installed" "rc" "$(cat "${WORK}/home/.demorc")"
}

test_dry_run_writes_nothing() {
  echo "dry run writes nothing"
  echo "untouched" > "${WORK}/home/.demorc"

  dots install 30 --dry-run

  check "file unchanged" "untouched" "$(cat "${WORK}/home/.demorc")"
}

test_install_creates_a_symlink() {
  echo "install links a link-mode path into the repo"

  dots pull .config/linked
  dots install 30

  local target=""
  if [[ -L "${WORK}/home/.config/linked" ]]; then
    target="$(readlink "${WORK}/home/.config/linked")"
  fi

  check "symlink points at the repo" "${WORK}/repo/home/.config/linked" "${target}"
  check "content readable through it" "linked-content" "$(cat "${WORK}/home/.config/linked/three.conf")"
}

test_link_absorbs_untracked_files() {
  echo "linking absorbs a file the repo did not have"

  # Undo the link, leave a real directory holding a file the repo has never
  # seen, and link again. Nothing may be lost.
  rm "${WORK}/home/.config/linked"
  mkdir -p "${WORK}/home/.config/linked"
  echo "three" > "${WORK}/home/.config/linked/three.conf"
  echo "only-live" > "${WORK}/home/.config/linked/four.conf"

  dots install 30

  check "untracked file survived" "only-live" "$(cat "${WORK}/home/.config/linked/four.conf")"
  check "it moved into the repo" "only-live" "$(cat "${WORK}/repo/home/.config/linked/four.conf")"
}

test_link_leaves_no_stash_behind() {
  echo "linking leaves no .dots-replaced-* directory behind"

  local leftovers
  leftovers="$(find "${WORK}/home" -maxdepth 3 -name '*.dots-replaced-*' | wc -l)"

  check "no stash directories" "0" "${leftovers}"
}

test_pull_skips_linked_paths() {
  echo "pull leaves an already-linked path alone"

  echo "edited-in-place" > "${WORK}/home/.config/linked/three.conf"
  dots pull

  check "the edit is in the repo with no copy step" \
    "edited-in-place" "$(cat "${WORK}/repo/home/.config/linked/three.conf")"
}

main() {
  setup

  test_pull_copies_tracked_paths
  test_pull_honours_excludes
  test_status_is_clean_after_pull
  test_status_flags_an_unlinked_path
  test_status_sees_drift
  test_install_restores_from_the_repo
  test_install_backs_up_what_it_replaces
  test_dry_run_writes_nothing
  test_install_creates_a_symlink
  test_link_absorbs_untracked_files
  test_link_leaves_no_stash_behind
  test_pull_skips_linked_paths

  echo ""
  if [[ ${FAILURES} -eq 0 ]]; then
    echo "all tests passed"
    return 0
  fi

  echo "${FAILURES} test(s) failed" >&2
  return 1
}

main "$@"
