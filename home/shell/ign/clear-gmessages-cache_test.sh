#!/usr/bin/env bash
# Tests clear-gmessages-cache.sh against a fake daemon and temporary XDG
# directories, so the real store and the live daemon are never touched.
#
#   ./ign/clear-gmessages-cache_test.sh
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRATCH="$(mktemp -d)"
trap 'rm -rf -- "${SCRATCH}"' EXIT

fail() {
  echo $'\e[31mFAIL:\e[0m' "$*" >&2
  exit 1
}

# A stand-in for `gmessagesd serve` that exits on SIGTERM, as the real one
# does once its cookies are saved, and leaves a mark saying it did.
fake_daemon="${SCRATCH}/gmessagesd"
stopped="${SCRATCH}/stopped"
cat > "${fake_daemon}" <<EOF
#!/usr/bin/env bash
trap 'touch "${stopped}"; exit 0' TERM
while true; do
  sleep 0.1
done
EOF
chmod +x "${fake_daemon}"

export XDG_STATE_HOME="${SCRATCH}/state"
export XDG_CACHE_HOME="${SCRATCH}/cache"
export GMESSAGESD_BIN="${fake_daemon}"
mkdir -p "${XDG_STATE_HOME}/gmessagesd" "${XDG_CACHE_HOME}/gmessagesd/media"
for name in messages.db messages.db-wal messages.db-shm session.json; do
  echo x > "${XDG_STATE_HOME}/gmessagesd/${name}"
done
echo x > "${XDG_CACHE_HOME}/gmessagesd/media/photo.jpg"

# Started under the command line the real daemon has, which is what the
# script looks for. Run directly, a script's command line starts with bash.
(exec -a "${fake_daemon} serve" bash "${fake_daemon}") &
for _ in $(seq 50); do
  if pgrep -f -- "^${fake_daemon} serve" > /dev/null; then
    break
  fi
  sleep 0.1
done

"${HERE}/clear-gmessages-cache.sh" 2> "${SCRATCH}/log"

if [ ! -e "${stopped}" ]; then
  fail "the daemon was not stopped"
fi
for name in messages.db messages.db-wal messages.db-shm; do
  if [ -e "${XDG_STATE_HOME}/gmessagesd/${name}" ]; then
    fail "${name} was kept"
  fi
done
if [ -e "${XDG_CACHE_HOME}/gmessagesd" ]; then
  fail "the cache directory was kept"
fi
if [ ! -e "${XDG_STATE_HOME}/gmessagesd/session.json" ]; then
  fail "the pairing was removed"
fi

# A second run, with nothing left to clear and no daemon, still succeeds.
"${HERE}/clear-gmessages-cache.sh" 2> "${SCRATCH}/log"

echo $'\e[32mPASS\e[0m' >&2
