#!/usr/bin/env bash
# Fuzzy-pick any tab in the session and focus it.
set -euo pipefail

# The picker runs as a herdr popup pane, so it inherits the herdr server's
# environment rather than a shell rc. Point fzf at the option file the active
# Omarchy theme generates when the server started without it.
OMARCHY_FZF_OPTS="${HOME}/.local/state/omarchy/current/theme/fzf.opts"
if [ -z "${FZF_DEFAULT_OPTS_FILE:-}" ] && [ -f "${OMARCHY_FZF_OPTS}" ]; then
  export FZF_DEFAULT_OPTS_FILE="${OMARCHY_FZF_OPTS}"
fi

# The popup floats over a terminal drawn at less than full opacity, and a cell
# only escapes that opacity once something paints an explicit background. fzf
# leaves its background at the terminal default, so repaint it in the theme's
# background color to make the popup interior solid.
if solid_background="$(omarchy-theme-color background)"; then
  export FZF_DEFAULT_OPTS="${FZF_DEFAULT_OPTS:-} --color=bg:${solid_background},gutter:${solid_background},preview-bg:${solid_background}"
fi

herdr="${HERDR_BIN_PATH:-herdr}"
# The server derives HERDR_BIN_PATH from /proc/self/exe, so it carries a
# " (deleted)" suffix once an upgrade replaces the binary underneath a
# running server. Fall back to PATH rather than failing to exec.
[ -x "$herdr" ] || herdr=herdr

workspaces=$("$herdr" workspace list)
tabs=$("$herdr" tab list)

rows=$(jq -rn --argjson ws "$workspaces" --argjson tabs "$tabs" '
  ($ws.result.workspaces | map({key: .workspace_id, value: .label}) | from_entries) as $names
  | $tabs.result.tabs[]
  | [ .tab_id
    , (if .focused then "*" else " " end)
    , (($names[.workspace_id]) // .workspace_id)
    , .label
    , (if .agent_status == "unknown" then "" else .agent_status end)
    ]
  | @tsv
' | awk -F'\t' '{ printf "%s\t%s %s\t%s\t%s\n", $1, $2, $4, $3, $5 }')

[ -n "$rows" ] || exit 0

selection=$(
  printf '%s\n' "$rows" |
    column -t -s $'\t' -o $'\t' |
    fzf --delimiter=$'\t' \
        --with-nth=2.. \
        --prompt='tab > ' \
        --layout=reverse \
        --info=inline \
        --height=100% \
        --no-multi
) || exit 0

tab_id=${selection%%$'\t'*}
tab_id=${tab_id%%[[:space:]]*}
[ -n "$tab_id" ] || exit 0

"$herdr" tab focus "$tab_id" >/dev/null
