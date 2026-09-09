#!/usr/bin/env bash

# Every shape of notification this desktop produces, clicked.
#
# Drives the RUNNING shell over IPC: `notifs invokeLast` is the same
# NotifData.invokeDefault() a pointer click calls, so this covers the click path
# without a pointer. To drive a real one instead, against the sandbox rather
# than the live session, see ign/wl-click. It sends
# real notifications and removes them again, and one case opens and closes the
# messages panel, so expect a few seconds of visible activity.
#
# The tenth case, a notification restored from history after a restart, needs a
# second shell reading the same state file:
#
#   omarchy-notification-send "R" "restored" --exec touch /tmp/r2-restored
#   ~/.claude/skills/quickshell-config/scripts/qs-sandbox start
#   qs ipc --pid "$(pgrep -f '^qs -p '"$HOME"'/shell' | tail -1)" call notifs invokeLast
#   test -f /tmp/r2-restored

set -uo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORK="$(mktemp -d)"
SHELL_DIR="$(dirname "${DIR}")"
QS=(qs -p "${SHELL_DIR}")
APP=r2-click-matrix
passed=0
failed=0

trap 'rm -rf "${WORK}"' EXIT

report() {
  if [[ $1 == pass ]]; then
    printf '\033[1;32mPASS\033[0m  %s\n' "$2"
    passed=$((passed + 1))
  else
    printf '\033[1;31mFAIL\033[0m  %s -- %s\n' "$2" "${3:-}"
    failed=$((failed + 1))
  fi
}

click() { "${QS[@]}" ipc call notifs invokeLast > /dev/null 2>&1; }

stored_argv() {
  python3 - "$1" <<'PY'
import json, os, sys
history = os.path.expanduser("~/.local/state/caelestia/notifs.json")
rows = json.load(open(history))
row = next((r for r in rows if r.get("summary") == sys.argv[1]), None)
print(json.dumps(row.get("execArgv")) if row else "missing")
PY
}

printf '\033[1;34m==>\033[0m Clicking one notification of each shape\n' >&2

# An omarchy toast: the click command rides in the omarchy-exec-argv hint.
omarchy-notification-send "Matrix 1" "omarchy exec hint" --app-name "${APP}" --exec touch "${WORK}/one"
sleep 1 && click && sleep 1
[[ -f ${WORK}/one ]] &&
  report pass "omarchy --exec runs the command" ||
  report fail "omarchy --exec runs the command" "no sentinel"

# Arguments reach the program as written, never through a shell's tokenizer.
omarchy-notification-send "Matrix 2" "hostile argv" --app-name "${APP}" --exec touch "${WORK}/two \$(id) ;x"
sleep 1 && click && sleep 1
[[ -f "${WORK}/two \$(id) ;x" ]] &&
  report pass "argv stays literal" ||
  report fail "argv stays literal" "no sentinel"

# A live sender's canonical action. notify-send -A waits and prints the key.
notify-send --app-name="${APP}" -A default=Open "Matrix 3" "canonical default" > "${WORK}/three" 2>&1 &
sleep 1 && click && sleep 1
[[ $(cat "${WORK}/three" 2> /dev/null) == default ]] &&
  report pass "canonical default action invoked" ||
  report fail "canonical default action invoked" "got '$(cat "${WORK}/three" 2> /dev/null)'"

# One action and no default: the card has only one thing it can mean.
notify-send --app-name="${APP}" -A edit=Edit "Matrix 4" "lone action" > "${WORK}/four" 2>&1 &
sleep 1 && click && sleep 1
[[ $(cat "${WORK}/four" 2> /dev/null) == edit ]] &&
  report pass "lone action invoked" ||
  report fail "lone action invoked" "got '$(cat "${WORK}/four" 2> /dev/null)'"

# Two actions and no default: guessing one would fire the wrong thing.
notify-send --app-name="${APP}" -A edit=Edit -A share=Share "Matrix 5" "ambiguous" > "${WORK}/five" 2>&1 &
ambiguous=$!
sleep 1 && click && sleep 1
[[ -z $(cat "${WORK}/five" 2> /dev/null) ]] &&
  report pass "ambiguous actions invoke nothing" ||
  report fail "ambiguous actions invoke nothing" "got '$(cat "${WORK}/five" 2> /dev/null)'"
kill "${ambiguous}" 2> /dev/null

notify-send --app-name="${APP}" -A share=Share -A default=Open "Matrix 6" "default wins" > "${WORK}/six" 2>&1 &
sleep 1 && click && sleep 1
[[ $(cat "${WORK}/six" 2> /dev/null) == default ]] &&
  report pass "default wins over a sibling" ||
  report fail "default wins over a sibling" "got '$(cat "${WORK}/six" 2> /dev/null)'"

# Most notifications carry neither. Clicking one must not throw.
notify-send --app-name="${APP}" "Matrix 7" "no action, no hint"
sleep 1 && click && sleep 1
"${QS[@]}" ipc call notifs invokeLast > /dev/null 2>&1 &&
  report pass "actionless notification is a no-op" ||
  report fail "actionless notification is a no-op" "IPC errored"

# A hint that is valid JSON but not an argv must never become a command.
busctl --user call org.freedesktop.Notifications /org/freedesktop/Notifications \
  org.freedesktop.Notifications Notify "susssasa{sv}i" \
  "${APP}" 0 "" "Matrix 8" "malformed hint" 0 1 omarchy-exec-argv s '"touch"' 4000 > /dev/null
sleep 2
malformed="$(stored_argv "Matrix 8")"
[[ ${malformed} == "[]" ]] &&
  report pass "malformed hint fails closed" ||
  report fail "malformed hint fails closed" "stored ${malformed}"

# A text: the hint re-enters the shell over IPC and shows the thread. The
# thread has to be a real one, so the id comes from the daemon's own store.
store="${HOME}/.local/state/gmessagesd/messages.db"
conversation=""
if [[ -f ${store} ]]; then
  cp "${store}" "${WORK}/store.db"
  conversation="$(sqlite3 "${WORK}/store.db" 'select id from conversations limit 1;' 2> /dev/null)"
fi

if [[ -z ${conversation} ]]; then
  report fail "a text opens its thread" "no conversation in ${store}"
else
  was_open="$("${QS[@]}" ipc call drawers isOpen messages 2> /dev/null)"
  notify-send --app-name=Messages \
    --hint="string:omarchy-exec-argv:[\"qs\",\"-p\",\"${SHELL_DIR}\",\"ipc\",\"call\",\"messages\",\"open\",\"google\",\"${conversation}\"]" \
    "Matrix 9" "a text opens its thread"
  sleep 1 && click && sleep 2
  [[ $("${QS[@]}" ipc call drawers isOpen messages 2> /dev/null) == 1 ]] &&
    report pass "a text opens its thread" ||
    report fail "a text opens its thread" "the messages panel stayed shut"
  [[ ${was_open} == 1 ]] || "${QS[@]}" ipc call drawers toggle messages > /dev/null 2>&1
fi

"${QS[@]}" ipc call notifs clearFrom "${APP}" > /dev/null 2>&1
"${QS[@]}" ipc call notifs clearFrom Messages > /dev/null 2>&1

printf '\n%s passed, %s failed\n' "${passed}" "${failed}"
[[ ${failed} -eq 0 ]]
