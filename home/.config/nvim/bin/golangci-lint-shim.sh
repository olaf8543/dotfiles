#!/usr/bin/env bash
#
# Route a golangci-lint run to the binary matching the config the target uses.
#
# golangci-lint v2 rejects a v1-format config while loading it, and v1 rejects a
# v2 one, both with exit code 3. A single pinned binary therefore cannot serve
# both a repository that has migrated and one that has not, so the choice is
# made per invocation here.
#
# nvim-lint picks its golangci-lint flags once, at plugin-load time, from
# whichever binary was on PATH then. Those flags cannot be trusted to match the
# binary this ends up running, so everything but the trailing target path is
# discarded and rebuilt below.
#
# Usage: config/nvim/bin/golangci-lint-shim.sh run [flags...] <file-or-directory>
#
# The v2 binary comes from mason. Install the v1 one by building the version CI
# pins with the local Go toolchain, which is what our repos' own setup scripts
# do -- the prebuilt release binaries are built against an older Go and refuse
# to run against a module targeting a newer one:
#
#   GOBIN="${HOME}/.local/bin" go install \
#     github.com/golangci/golangci-lint/cmd/golangci-lint@v1.64.8
#   mv "${HOME}/.local/bin/golangci-lint" "${HOME}/.local/bin/golangci-lint-v1"

set -euo pipefail

GOLANGCI_LINT_V1="${GOLANGCI_LINT_V1:-${HOME}/.local/bin/golangci-lint-v1}"
GOLANGCI_LINT_V2="${GOLANGCI_LINT_V2:-${HOME}/.local/share/nvim/mason/bin/golangci-lint}"

# Toolchain to run v1 under when the target sits outside any module, so there is
# no go.mod to take a version from. v1.64.8 was released against Go 1.24 and
# cannot decode export data from anything newer.
GOLANGCI_LINT_V1_TOOLCHAIN="${GOLANGCI_LINT_V1_TOOLCHAIN:-go1.24.0}"

CONFIG_NAMES=(.golangci.yml .golangci.yaml .golangci.toml .golangci.json)

# The error v2 emits for a config it recognizes as pre-v2. Any other
# verification failure means a v2 config with a real problem, which should be
# reported by v2 rather than hidden behind a fallback to v1.
V1_CONFIG_MARKER="unsupported version of the configuration"

if [[ -t 2 ]]; then
    RED=$'\e[31m'
    RESET=$'\e[0m'
else
    RED=""
    RESET=""
fi

die() {
    printf '%sgolangci-lint-shim: %s%s\n' "${RED}" "$*" "${RESET}" >&2
    exit 2
}

# Echo the first of the named files found in `dir` or one of its ancestors. The
# walk stops at the repository root, mirroring how golangci-lint locates its own
# config, and echoes nothing when there is no match.
find_upward() {
    local dir="$1"
    shift
    local names=("$@")
    local name
    while true; do
        for name in "${names[@]}"; do
            if [[ -e "${dir}/${name}" ]]; then
                printf '%s\n' "${dir}/${name}"
                return 0
            fi
        done
        if [[ -d "${dir}/.git" ]]; then
            return 0
        fi
        if [[ "${dir}" == "/" ]]; then
            return 0
        fi
        dir="$(dirname "${dir}")"
    done
}

directory_of() {
    local target="$1"
    if [[ -d "${target}" ]]; then
        printf '%s\n' "${target}"
        return 0
    fi
    dirname "${target}"
}

# Echo "v1" or "v2" for the given config file.
config_flavor() {
    local config="$1"
    local output
    if output="$("${GOLANGCI_LINT_V2}" config verify --config "${config}" 2>&1)"; then
        printf 'v2\n'
        return 0
    fi
    case "${output}" in
        *"${V1_CONFIG_MARKER}"*)
            printf 'v1\n'
            ;;
        *)
            printf 'v2\n'
            ;;
    esac
}

# Echo the GOTOOLCHAIN value to run golangci-lint v1 under: the Go version the
# module targets, falling back to GOLANGCI_LINT_V1_TOOLCHAIN.
#
# v1 is pinned to an x/tools that cannot decode export data written by a newer
# Go. Run it under Go 1.27 and its typecheck pass reports every stdlib import as
# unresolvable; running it under the toolchain the module itself targets keeps
# its output usable, and matches the Go version CI installs.
go_toolchain_for() {
    local go_mod="$1"
    if [[ -z "${go_mod}" ]]; then
        printf '%s\n' "${GOLANGCI_LINT_V1_TOOLCHAIN}"
        return 0
    fi
    local version
    version="$(go mod edit -json "${go_mod}" | jq -r '.Go // empty')"
    if [[ -z "${version}" ]]; then
        printf '%s\n' "${GOLANGCI_LINT_V1_TOOLCHAIN}"
        return 0
    fi
    # GOTOOLCHAIN names a full goX.Y.Z release, while a go.mod directive may
    # carry only two components.
    case "${version}" in
        *.*.*) ;;
        *) version="${version}.0" ;;
    esac
    printf 'go%s\n' "${version}"
}

run_v1() {
    local config="$1"
    local target="$2"
    local run_dir="$3"
    local toolchain="$4"

    local args=(
        run
        --out-format json
        --issues-exit-code=0
        --show-stats=false
        --print-issued-lines=false
        --print-linter-name=false
        # Several buffers can lint at once; without this they serialize on
        # golangci-lint's lock file and time out instead of waiting.
        --allow-parallel-runners
    )
    if [[ -n "${config}" ]]; then
        args+=(--config "${config}")
    fi

    local output
    output="$(GOTOOLCHAIN="${toolchain}" "${GOLANGCI_LINT_V1}" "${args[@]}" "${target}")"

    # v1 has no --path-mode, so its Pos.Filename values come out relative to the
    # working directory. nvim-lint matches them against the buffer's absolute
    # path, so absolutize them here to keep v1 and v2 output interchangeable.
    printf '%s' "${output}" | jq --arg root "${run_dir}" \
        '(.Issues // []) |= map(.Pos.Filename |= (if startswith("/") then . else $root + "/" + . end))'
}

run_v2() {
    local config="$1"
    local target="$2"

    local args=(
        run
        --output.json.path=stdout
        # Blank out every file destination a config might set, or the JSON that
        # has to reach stdout is written to disk instead.
        --output.text.path=
        --output.tab.path=
        --output.html.path=
        --output.checkstyle.path=
        --output.code-climate.path=
        --output.junit-xml.path=
        --output.teamcity.path=
        --output.sarif.path=
        --issues-exit-code=0
        --show-stats=false
        --path-mode=abs
        --allow-parallel-runners
    )
    if [[ -n "${config}" ]]; then
        args+=(--config "${config}")
    fi

    exec "${GOLANGCI_LINT_V2}" "${args[@]}" "${target}"
}

main() {
    if [[ "$#" -eq 0 ]]; then
        die "expected a target path"
    fi

    local argv=("$@")
    local target
    target="$(realpath "${argv[$# - 1]}")"

    local target_dir
    target_dir="$(directory_of "${target}")"

    local config
    config="$(find_upward "${target_dir}" "${CONFIG_NAMES[@]}")"

    local go_mod
    go_mod="$(find_upward "${target_dir}" go.mod)"

    # Run from the module root so golangci-lint can load the package graph, the
    # way it would in CI, and lint the target's whole package so cross-file
    # references resolve.
    #
    # Outside a module there is no package to load: golangci-lint reports "no go
    # files to analyze" for a directory, and only a file path gets it to look at
    # the buffer at all.
    local run_dir="${target_dir}"
    local lint_target="${target}"
    if [[ -n "${go_mod}" ]]; then
        run_dir="$(dirname "${go_mod}")"
        lint_target="${target_dir}"
    fi
    cd "${run_dir}"

    local flavor="v2"
    if [[ -n "${config}" ]]; then
        flavor="$(config_flavor "${config}")"
    fi

    if [[ "${flavor}" == "v1" ]]; then
        if [[ ! -x "${GOLANGCI_LINT_V1}" ]]; then
            die "${config} is a v1 config but ${GOLANGCI_LINT_V1} is missing"
        fi
        local toolchain
        toolchain="$(go_toolchain_for "${go_mod}")"
        run_v1 "${config}" "${lint_target}" "${run_dir}" "${toolchain}"
        return 0
    fi

    if [[ ! -x "${GOLANGCI_LINT_V2}" ]]; then
        die "${GOLANGCI_LINT_V2} is missing"
    fi
    run_v2 "${config}" "${lint_target}"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    main "$@"
fi
