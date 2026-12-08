# yazi theme generated from the active Omarchy theme's colors.toml, with the
# same color choices as superfile.toml.tpl so yazi and spf look alike.
# ~/.config/yazi/theme.toml links to the rendered copy, and yazi reads it at
# launch, so a theme change reaches the next yazi you open.
# Keys: https://yazi-rs.github.io/docs/configuration/theme
#
# Nothing sets a background for the whole screen, so the terminal's own
# background and opacity show through, as in every other TUI.

[mgr]
cwd = { fg = "{{ blue }}" }

find_keyword  = { fg = "{{ magenta }}", bold = true, underline = true }
find_position = { fg = "{{ magenta }}", bold = true }

marker_copied   = { fg = "{{ green }}", bg = "{{ green }}" }
marker_cut      = { fg = "{{ red }}", bg = "{{ red }}" }
marker_marked   = { fg = "{{ cyan }}", bg = "{{ cyan }}" }
marker_selected = { fg = "{{ accent }}", bg = "{{ accent }}" }

count_copied   = { fg = "{{ darker_background }}", bg = "{{ green }}" }
count_cut      = { fg = "{{ darker_background }}", bg = "{{ red }}" }
count_selected = { fg = "{{ darker_background }}", bg = "{{ accent }}" }

border_style = { fg = "{{ mix muted background 50% }}" }

# The hovered row in each column. spf's selected item is accent on selection.
[indicator]
parent  = { fg = "{{ foreground }}", bg = "{{ lighter_background }}" }
current = { fg = "{{ accent }}", bg = "{{ selection }}", bold = true }
preview = { fg = "{{ accent }}", bg = "{{ lighter_background }}" }

[tabs]
active   = { fg = "{{ darker_background }}", bg = "{{ accent }}", bold = true }
inactive = { fg = "{{ accent }}", bg = "{{ lighter_background }}" }

[mode]
normal_main = { fg = "{{ darker_background }}", bg = "{{ accent }}", bold = true }
normal_alt  = { fg = "{{ accent }}", bg = "{{ lighter_background }}" }
select_main = { fg = "{{ darker_background }}", bg = "{{ magenta }}", bold = true }
select_alt  = { fg = "{{ magenta }}", bg = "{{ lighter_background }}" }
unset_main  = { fg = "{{ darker_background }}", bg = "{{ red }}", bold = true }
unset_alt   = { fg = "{{ red }}", bg = "{{ lighter_background }}" }

[status]
perm_sep   = { fg = "{{ muted }}" }
perm_type  = { fg = "{{ green }}" }
perm_read  = { fg = "{{ bright_yellow }}" }
perm_write = { fg = "{{ red }}" }
perm_exec  = { fg = "{{ cyan }}" }
progress_label  = { fg = "{{ foreground }}", bold = true }
progress_normal = { fg = "{{ accent }}", bg = "{{ lighter_background }}" }
progress_error  = { fg = "{{ red }}", bg = "{{ lighter_background }}" }

# Popups take spf's modal colors: accent border and title, cyan hotkeys.
[which]
border          = { fg = "{{ accent }}" }
cand            = { fg = "{{ cyan }}" }
rest            = { fg = "{{ muted }}" }
desc            = { fg = "{{ foreground }}" }
separator_style = { fg = "{{ muted }}" }

[confirm]
border  = { fg = "{{ accent }}" }
title   = { fg = "{{ accent }}", bold = true }
btn_yes = { fg = "{{ darker_background }}", bg = "{{ green }}" }
btn_no  = { fg = "{{ darker_background }}", bg = "{{ red }}" }

[spot]
border   = { fg = "{{ accent }}" }
title    = { fg = "{{ accent }}", bold = true }
tbl_col  = { fg = "{{ blue }}" }
tbl_cell = { fg = "{{ accent }}", bg = "{{ selection }}" }

[notify]
title_info  = { fg = "{{ green }}" }
title_warn  = { fg = "{{ bright_yellow }}" }
title_error = { fg = "{{ red }}" }

[pick]
border   = { fg = "{{ accent }}" }
active   = { fg = "{{ accent }}", bg = "{{ selection }}", bold = true }
inactive = { fg = "{{ foreground }}" }

[input]
border   = { fg = "{{ accent }}" }
title    = { fg = "{{ accent }}", bold = true }
value    = { fg = "{{ bright_foreground }}" }
selected = { bg = "{{ selection }}" }

[cmp]
border   = { fg = "{{ accent }}" }
active   = { fg = "{{ accent }}", bg = "{{ selection }}" }
inactive = { fg = "{{ foreground }}" }

[tasks]
border  = { fg = "{{ accent }}" }
title   = { fg = "{{ accent }}", bold = true }
hovered = { fg = "{{ accent }}", bg = "{{ selection }}" }

[help]
border  = { fg = "{{ accent }}" }
chord   = { fg = "{{ cyan }}" }
action  = { fg = "{{ foreground }}" }
hovered = { fg = "{{ accent }}", bg = "{{ selection }}", bold = true }

# Every name in the foreground, as spf draws them, instead of yazi's colors by
# file type. Broken symlinks and missing files still get a red background.
# yazi 26.9 has no prepend_rules here, so this list replaces yazi's own.
[filetype]
rules = [
	{ mime = "vfs/{absent,stale}", fg = "{{ muted }}" },
	{ url = "*", is = "orphan", bg = "{{ red }}" },
	{ url = "*", is = "dummy", bg = "{{ red }}" },
	{ url = "*/", is = "dummy", bg = "{{ red }}" },
	{ url = "*", fg = "{{ foreground }}" },
	{ url = "*/", fg = "{{ foreground }}" },
]

# Blue folder icons, as spf's directory_icon_color. Special folders (.git,
# .config, ...) keep yazi's own icon colors.

[icon]
prepend_conds = [
	{ if = "dir", text = "", fg = "{{ blue }}" },
]
