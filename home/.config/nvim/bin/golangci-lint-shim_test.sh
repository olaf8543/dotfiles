#!/usr/bin/env bash
#
# Tests for golangci-lint-shim.sh.
#
# Usage: ./config/nvim/bin/golangci-lint-shim_test.sh
#
# The end-to-end cases build throwaway Go modules and run the real linters, so
# the first run may pull the Go toolchain a fixture module targets.

set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source-path=SCRIPTDIR
source "${HERE}/golangci-lint-shim.sh"

FIXTURES="$(mktemp -d)"
trap 'rm -rf "${FIXTURES}"' EXIT

failures=0

check_equal() {
    local name="$1"
    local expected="$2"
    local actual="$3"
    if [[ "${expected}" == "${actual}" ]]; then
        printf 'ok   %s\n' "${name}"
        return 0
    fi
    printf 'FAIL %s\n  expected: %s\n  actual:   %s\n' "${name}" "${expected}" "${actual}"
    failures=$((failures + 1))
}

# Build a module at `dir` whose main.go has one ineffectual assignment, with the
# given .golangci.yml body (empty body means no config file at all).
write_module() {
    local dir="$1"
    local go_version="$2"
    local config="$3"

    mkdir -p "${dir}"
    printf 'module example.com/%s\n\ngo %s\n' "$(basename "${dir}")" "${go_version}" >"${dir}/go.mod"
    cat >"${dir}/main.go" <<'GO'
package main

import "fmt"

func main() {
	x := 1
	x = 2
	fmt.Println(x)
}
GO
    if [[ -n "${config}" ]]; then
        printf '%s' "${config}" >"${dir}/.golangci.yml"
    fi
}

test_find_upward_picks_nearest() {
    local root="${FIXTURES}/upward"
    mkdir -p "${root}/outer/inner"
    touch "${root}/outer/.golangci.yml"
    touch "${root}/outer/inner/.golangci.yaml"
    check_equal "find_upward picks the nearest match" \
        "${root}/outer/inner/.golangci.yaml" \
        "$(find_upward "${root}/outer/inner" "${CONFIG_NAMES[@]}")"
}

test_find_upward_stops_at_repository_root() {
    local root="${FIXTURES}/bounded"
    mkdir -p "${root}/repo/pkg" "${root}/repo/.git"
    touch "${root}/.golangci.yml"
    check_equal "find_upward stops at the repository root" \
        "" \
        "$(find_upward "${root}/repo/pkg" "${CONFIG_NAMES[@]}")"
}

test_directory_of() {
    local root="${FIXTURES}/dirof"
    mkdir -p "${root}"
    touch "${root}/main.go"
    check_equal "directory_of a file" "${root}" "$(directory_of "${root}/main.go")"
    check_equal "directory_of a directory" "${root}" "$(directory_of "${root}")"
}

test_go_toolchain_pads_two_component_versions() {
    local root="${FIXTURES}/toolchain"
    write_module "${root}" "1.24" ""
    check_equal "go_toolchain_for pads a two-component version" \
        "go1.24.0" \
        "$(go_toolchain_for "${root}/go.mod")"
}

test_go_toolchain_keeps_three_component_versions() {
    local root="${FIXTURES}/toolchain-patch"
    write_module "${root}" "1.23.12" ""
    check_equal "go_toolchain_for keeps a three-component version" \
        "go1.23.12" \
        "$(go_toolchain_for "${root}/go.mod")"
}

test_go_toolchain_without_module() {
    check_equal "go_toolchain_for without a module" "${GOLANGCI_LINT_V1_TOOLCHAIN}" "$(go_toolchain_for "")"
}

test_config_flavor_detects_v1() {
    local config="${FIXTURES}/v1.golangci.yml"
    printf 'run:\n  timeout: 5m\n' >"${config}"
    check_equal "config_flavor detects a v1 config" "v1" "$(config_flavor "${config}")"
}

test_config_flavor_detects_v2() {
    local config="${FIXTURES}/v2.golangci.yml"
    printf 'version: "2"\n\nlinters:\n  enable:\n    - ineffassign\n' >"${config}"
    check_equal "config_flavor detects a v2 config" "v2" "$(config_flavor "${config}")"
}

# A v2 config with a real error must stay on v2, so the error reaches the user
# instead of being masked by a fallback to the other binary.
test_config_flavor_keeps_invalid_v2_on_v2() {
    local config="${FIXTURES}/broken.golangci.yml"
    printf 'version: "2"\n\nbogus_key: 1\n' >"${config}"
    check_equal "config_flavor keeps an invalid v2 config on v2" "v2" "$(config_flavor "${config}")"
}

# Echo the linters that reported on the module's main.go, comma separated.
lint_fixture() {
    local dir="$1"
    "${HERE}/golangci-lint-shim.sh" run "${dir}/main.go" |
        jq -r --arg f "${dir}/main.go" \
            '[.Issues[]? | select(.Pos.Filename == $f) | .FromLinter] | sort | join(",")'
}

test_lints_module_with_v1_config() {
    local root="${FIXTURES}/e2e-v1"
    write_module "${root}" "1.24" "$(printf 'run:\n  timeout: 5m\n\nlinters:\n  enable:\n    - ineffassign\n')"
    check_equal "lints a module with a v1 config" "ineffassign" "$(lint_fixture "${root}")"
}

test_lints_module_with_v2_config() {
    local root="${FIXTURES}/e2e-v2"
    write_module "${root}" "1.24" "$(printf 'version: "2"\n\nlinters:\n  enable:\n    - ineffassign\n')"
    check_equal "lints a module with a v2 config" "ineffassign" "$(lint_fixture "${root}")"
}

# A file outside any module has no package to load, so golangci-lint has to be
# pointed at the file itself rather than its directory.
test_lints_loose_file_without_config() {
    local root="${FIXTURES}/e2e-loose"
    write_module "${root}" "1.24" ""
    rm "${root}/go.mod"
    check_equal "lints a file outside any module" "ineffassign" "$(lint_fixture "${root}")"
}

test_lints_loose_file_with_v1_config() {
    local root="${FIXTURES}/e2e-loose-v1"
    write_module "${root}" "1.24" "$(printf 'run:\n  timeout: 5m\n\nlinters:\n  enable:\n    - ineffassign\n')"
    rm "${root}/go.mod"
    check_equal "lints a file outside any module with a v1 config" \
        "ineffassign" "$(lint_fixture "${root}")"
}

test_lints_module_without_config() {
    local root="${FIXTURES}/e2e-none"
    write_module "${root}" "1.24" ""
    check_equal "lints a module with no config" "ineffassign" "$(lint_fixture "${root}")"
}

main_test() {
    test_find_upward_picks_nearest
    test_find_upward_stops_at_repository_root
    test_directory_of
    test_go_toolchain_pads_two_component_versions
    test_go_toolchain_keeps_three_component_versions
    test_go_toolchain_without_module
    test_config_flavor_detects_v1
    test_config_flavor_detects_v2
    test_config_flavor_keeps_invalid_v2_on_v2
    test_lints_module_with_v1_config
    test_lints_module_with_v2_config
    test_lints_module_without_config
    test_lints_loose_file_without_config
    test_lints_loose_file_with_v1_config

    if [[ "${failures}" -gt 0 ]]; then
        printf '\n%d test(s) failed\n' "${failures}" >&2
        exit 1
    fi
    printf '\nall tests passed\n'
}

main_test
