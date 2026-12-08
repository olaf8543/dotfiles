#!/usr/bin/env bash
# Tests for float.sh. Run from the repo root: ./float/float_test.sh
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${HERE}/float.sh"

failures=0

check_equal() {
  local label="$1"
  local want="$2"
  local got="$3"
  if [ "${want}" = "${got}" ]; then
    printf '\033[32mok\033[0m   %s\n' "${label}"
  else
    printf '\033[31mFAIL\033[0m %s: want %s, got %s\n' "${label}" "${want}" "${got}" >&2
    failures=$((failures + 1))
  fi
}

check_unequal() {
  local label="$1"
  local left="$2"
  local right="$3"
  if [ "${left}" != "${right}" ]; then
    printf '\033[32mok\033[0m   %s\n' "${label}"
  else
    printf '\033[31mFAIL\033[0m %s: both were %s\n' "${label}" "${left}" >&2
    failures=$((failures + 1))
  fi
}

test_name_is_stable_per_directory() {
  check_equal "same directory yields the same session" \
    "$(session_name_for /home/oh/.config/herdr)" \
    "$(session_name_for /home/oh/.config/herdr)"
}

test_name_separates_directories() {
  check_unequal "different directories yield different sessions" \
    "$(session_name_for /home/oh/proj-a)" \
    "$(session_name_for /home/oh/proj-b)"
}

test_name_separates_same_basename() {
  check_unequal "same basename in different parents stays distinct" \
    "$(session_name_for /home/oh/a/src)" \
    "$(session_name_for /home/oh/b/src)"
}

test_name_holds_no_tmux_metacharacters() {
  local name
  name="$(session_name_for /home/oh/.config/herdr)"
  case "${name}" in
    *[.:]*)
      printf '\033[31mFAIL\033[0m name contains . or :: %s\n' "${name}" >&2
      failures=$((failures + 1))
      ;;
    *)
      printf '\033[32mok\033[0m   name has no tmux metacharacters (%s)\n' "${name}"
      ;;
  esac
}

test_missing_directory_falls_back_home() {
  local got
  got="$(HERDR_ACTIVE_PANE_CWD=/nonexistent/path target_dir 2>/dev/null)"
  check_equal "missing cwd falls back to HOME" "${HOME}" "${got}"
}

test_name_is_stable_per_directory
test_name_separates_directories
test_name_separates_same_basename
test_name_holds_no_tmux_metacharacters
test_missing_directory_falls_back_home

if [ "${failures}" -ne 0 ]; then
  printf '\033[31m%d test(s) failed\033[0m\n' "${failures}" >&2
  exit 1
fi
printf '\033[32mall tests passed\033[0m\n'
