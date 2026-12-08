#!/usr/bin/env bash
# Tests for pick-dir.sh. Run from the repo root:
#   ./home/.config/herdr/plugins/zoxide-jump/pick-dir_test.sh
# Stub zoxide and ya stand in for the real ones, so nothing touches the real
# zoxide database or a running yazi.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STUBS="$(mktemp -d)"
trap 'rm -rf "${STUBS}"' EXIT

failures=0

check_equal() {
  local label="$1"
  local want="$2"
  local got="$3"
  if [ "${want}" = "${got}" ]; then
    printf '\033[32mok\033[0m   %s\n' "${label}"
  else
    printf '\033[31mFAIL\033[0m %s: want %q, got %q\n' "${label}" "${want}" "${got}" >&2
    failures=$((failures + 1))
  fi
}

# The zoxide stub logs its arguments and lists two directories. The fzf stub
# prints STUB_PICK and exits STUB_EXIT. The ya stub logs its arguments.
write_stubs() {
  cat > "${STUBS}/zoxide" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$@" > "${STUBS}/zoxide.args"
printf '%s\n' /there /elsewhere
EOF
  cat > "${STUBS}/fzf" <<EOF
#!/usr/bin/env bash
cat > /dev/null
printf '%s\n' "\${STUB_PICK:-}"
exit "\${STUB_EXIT:-0}"
EOF
  cat > "${STUBS}/ya" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$@" > "${STUBS}/ya.args"
EOF
  chmod +x "${STUBS}/zoxide" "${STUBS}/fzf" "${STUBS}/ya"
}

run_picker() {
  rm -f "${STUBS}/ya.args" "${STUBS}/zoxide.args"
  PATH="${STUBS}:${PATH}" "${HERE}/pick-dir.sh" 2>/dev/null
}

logged_args() {
  local name="$1"
  if [ -f "${STUBS}/${name}.args" ]; then
    cat "${STUBS}/${name}.args" | paste -sd ' '
  fi
}

test_choice_is_sent_to_yazi() {
  YAZI_ID=42 YAZI_CWD=/here STUB_PICK="/home/oh/dir with spaces" run_picker
  check_equal "chosen directory goes to the right yazi" \
    "emit-to 42 cd --raw /home/oh/dir with spaces" "$(logged_args ya)"
}

test_current_directory_is_excluded() {
  YAZI_ID=42 YAZI_CWD=/here STUB_PICK=/there run_picker
  check_equal "yazi's own directory is left out of the list" \
    "query --list --exclude /here" "$(logged_args zoxide)"
}

test_cancel_sends_nothing() {
  local status=0
  YAZI_ID=42 YAZI_CWD=/here STUB_EXIT=130 run_picker || status=$?
  check_equal "Escape exits cleanly" "0" "${status}"
  check_equal "Escape leaves yazi where it is" "" "$(logged_args ya)"
}

test_missing_yazi_id_fails() {
  local status=0
  env -u YAZI_ID YAZI_CWD=/here STUB_PICK=/there PATH="${STUBS}:${PATH}" "${HERE}/pick-dir.sh" 2>/dev/null || status=$?
  check_equal "no YAZI_ID is an error" "1" "${status}"
}

write_stubs
test_choice_is_sent_to_yazi
test_current_directory_is_excluded
test_cancel_sends_nothing
test_missing_yazi_id_fails

if [ "${failures}" -ne 0 ]; then
  printf '\033[31m%d test(s) failed\033[0m\n' "${failures}" >&2
  exit 1
fi
printf '\033[32mall tests passed\033[0m\n'
