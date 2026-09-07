#!/bin/bash

# Build the two compiled pieces of the shell.
#
#   ~/shell/build          the Caelestia C++ QML plugin the shell imports
#   ~/shell/ign/gmessagesd the Google Messages daemon behind the messages panel
#
# Run through the entrypoint: ./dots install 40

set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "${HERE}/lib/common.sh"

SHELL_DIR="${HOME}/shell"

# The tree is vendored, not cloned, so CMakeLists.txt cannot read these out of
# git and both have to be supplied. VERSION is the caelestia release this tree
# was forked from; it only ever reaches an about-box string.
SHELL_VERSION="2.4.0"
SHELL_GIT_REVISION="vendored"

build_qml_plugin() {
  if [[ ! -f "${SHELL_DIR}/CMakeLists.txt" ]]; then
    log_skip "${SHELL_DIR} has no CMakeLists.txt"
    return 0
  fi

  require_cmd cmake

  log_info "configuring ${SHELL_DIR}/build"
  run cmake -S "${SHELL_DIR}" -B "${SHELL_DIR}/build" \
    -DCMAKE_BUILD_TYPE=RelWithDebInfo \
    -DVERSION="${SHELL_VERSION}" \
    -DGIT_REVISION="${SHELL_GIT_REVISION}"

  log_info "building the QML plugin"
  run cmake --build "${SHELL_DIR}/build"

  log_ok "~/shell/build"
}

build_gmessagesd() {
  local dir="${SHELL_DIR}/ign/gmessagesd"

  if [[ ! -f "${dir}/go.mod" ]]; then
    log_skip "${dir} has no go.mod"
    return 0
  fi

  require_cmd go

  log_info "building gmessagesd"
  run env -C "${dir}" go build -o gmessagesd .

  log_ok "~/shell/ign/gmessagesd/gmessagesd"
}

build_qml_plugin
build_gmessagesd
