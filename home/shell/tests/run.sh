#!/usr/bin/env bash

set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
QMLTESTRUNNER="${QMLTESTRUNNER:-/usr/lib/qt6/bin/qmltestrunner}"

printf '\033[1;34m==>\033[0m Running QML logic tests\n' >&2
QT_QPA_PLATFORM=offscreen "${QMLTESTRUNNER}" -input "${DIR}"
