#!/bin/bash

# Unit test for home/.local/bin/omarchy-display-recover. Sources the script and
# exercises the parts that read machine state, with hyprctl and loginctl faked.
# It never switches a VT and never touches the real session.
#
# Run from the repo root: ./omarchy-display-recover_test.sh

set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SUBJECT="${HERE}/home/.local/bin/omarchy-display-recover"

FAILURES=0
WORK=""

setup() {
  WORK="$(mktemp -d)"
  trap teardown EXIT
  mkdir -p "${WORK}/bin"
}

teardown() {
  if [[ -n "${WORK}" ]]; then
    rm -rf "${WORK}"
  fi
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

# Write a fake `hyprctl monitors -j` that answers with the given JSON.
fake_hyprctl() {
  local payload="$1"
  cat > "${WORK}/bin/hyprctl" <<EOF
#!/bin/bash
cat <<'JSON'
${payload}
JSON
EOF
  chmod +x "${WORK}/bin/hyprctl"
}

# Run one snippet against the subject with the fakes on PATH.
in_subject() {
  local snippet="$1"
  env PATH="${WORK}/bin:${PATH}" bash -c "source '${SUBJECT}'; ${snippet}" 2>/dev/null
}

test_wedged_outputs_finds_a_stuck_monitor() {
  echo "wedged_outputs reports an enabled output with no mode"
  fake_hyprctl '[
    {"name":"eDP-1","width":1920,"height":1200,"disabled":false},
    {"name":"DP-8","width":0,"height":0,"disabled":false},
    {"name":"DP-11","width":0,"height":0,"disabled":false}
  ]'

  check "both externals listed" "DP-8 DP-11" "$(in_subject 'wedged_outputs | oneline' | sed 's/ $//')"
}

test_wedged_outputs_ignores_disabled_monitors() {
  echo "wedged_outputs ignores a monitor the user turned off"
  fake_hyprctl '[
    {"name":"eDP-1","width":1920,"height":1200,"disabled":false},
    {"name":"HDMI-A-1","width":0,"height":0,"disabled":true}
  ]'

  check "nothing reported" "" "$(in_subject 'wedged_outputs')"
}

test_wedged_outputs_is_quiet_when_healthy() {
  echo "wedged_outputs is quiet when every output has a mode"
  fake_hyprctl '[
    {"name":"eDP-1","width":1920,"height":1200,"disabled":false},
    {"name":"DP-8","width":1920,"height":1080,"disabled":false}
  ]'

  check "nothing reported" "" "$(in_subject 'wedged_outputs')"
}

test_check_exits_nonzero_when_stuck() {
  echo "check exits 1 while an output is stuck"
  fake_hyprctl '[{"name":"DP-8","width":0,"height":0,"disabled":false}]'

  local status="0"
  if ! in_subject 'cmd_check' >/dev/null; then
    status="1"
  fi

  check "nonzero exit" "1" "${status}"
}

test_free_vt_skips_occupied_terminals() {
  echo "free_vt skips VTs that hold a session, and the one we are on"

  # Sessions on VT 1 and 2; session 1 has no VT at all, reported as 0.
  local stubs='current_vt() { echo 3; }; session_vts() { printf "0\n1\n2\n"; };'

  check "picks the first genuinely free VT" "4" "$(in_subject "${stubs} free_vt")"
}

test_free_vt_fails_when_nothing_is_free() {
  echo "free_vt fails when every console VT is claimed"

  local stubs='current_vt() { echo 1; }; session_vts() { printf "2\n3\n4\n5\n6\n7\n8\n"; };'

  local status="0"
  if ! in_subject "${stubs} free_vt" >/dev/null; then
    status="1"
  fi

  check "nonzero exit" "1" "${status}"
}

test_recover_does_nothing_when_healthy() {
  echo "recover never bounces a VT when no output is stuck"
  fake_hyprctl '[{"name":"eDP-1","width":1920,"height":1200,"disabled":false}]'

  local stubs='bounce_vt() { echo BOUNCED; };'

  check "no bounce" "" "$(in_subject "${stubs} recover")"
}

test_recover_bounces_once_when_the_bounce_works() {
  echo "recover stops after the bounce that brings the output back"

  # First read reports a stuck output, every read after it reports health.
  # recover() reads in a command substitution, so the marker has to be a file.
  local marker="${WORK}/already-read"
  local stubs="
    wedged_outputs() {
      if [[ -e '${marker}' ]]; then return 0; fi
      touch '${marker}'
      echo DP-8
    }
    lock_active() { return 1; }
    bounce_vt() { echo BOUNCED; }
    notify() { :; }
  "

  check "exactly one bounce" "BOUNCED" "$(in_subject "${stubs} recover")"
}

test_recover_gives_up_after_max_attempts() {
  echo "recover gives up instead of bouncing forever"

  local stubs='
    wedged_outputs() { echo DP-8; }
    lock_active() { return 1; }
    bounce_vt() { echo BOUNCED; }
    notify() { :; }
  '

  check "capped at MAX_ATTEMPTS" "BOUNCED BOUNCED" "$(in_subject "${stubs} recover" | oneline_local)"
}

# The subject's own oneline() is not in scope out here.
oneline_local() {
  tr '\n' ' ' | sed 's/ $//'
}

main() {
  setup

  test_wedged_outputs_finds_a_stuck_monitor
  test_wedged_outputs_ignores_disabled_monitors
  test_wedged_outputs_is_quiet_when_healthy
  test_check_exits_nonzero_when_stuck
  test_free_vt_skips_occupied_terminals
  test_free_vt_fails_when_nothing_is_free
  test_recover_does_nothing_when_healthy
  test_recover_bounces_once_when_the_bounce_works
  test_recover_gives_up_after_max_attempts

  if [[ "${FAILURES}" -gt 0 ]]; then
    echo "${FAILURES} failure(s)" >&2
    exit 1
  fi
  echo "all tests passed"
}

main "$@"
