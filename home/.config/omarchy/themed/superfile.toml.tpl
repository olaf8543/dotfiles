# superfile theme generated from the active Omarchy theme's colors.toml.
# ~/.config/superfile/theme/omarchy.toml links to the rendered copy, and spf
# reads it at launch, so a theme change reaches the next spf you open.
# Keys: https://superfile.dev/configure/custom-theme/

# Only used when config.toml sets code_previewer = "". With "bat", previews
# take the terminal's ANSI palette instead (the fish wrapper sets BAT_THEME).
code_syntax_highlight = "monokai"

full_screen_fg = "{{ foreground }}"
full_screen_bg = "{{ background }}"

gradient_color = ["{{ accent }}", "{{ magenta }}"]

file_panel_fg = "{{ foreground }}"
file_panel_bg = "{{ background }}"
file_panel_border = "{{ mix muted background 50% }}"
file_panel_border_active = "{{ accent }}"
file_panel_top_directory_icon = "{{ green }}"
# Blue like eza. Without it the generic folder icon renders in the terminal
# foreground. Special folders (.git, .config, ...) keep spf's own colors.
directory_icon_color = "{{ blue }}"
file_panel_top_path = "{{ blue }}"
file_panel_item_selected_fg = "{{ accent }}"
file_panel_item_selected_bg = "{{ selection }}"

footer_fg = "{{ foreground }}"
footer_bg = "{{ background }}"
footer_border = "{{ mix muted background 50% }}"
footer_border_active = "{{ accent }}"

sidebar_fg = "{{ foreground }}"
sidebar_bg = "{{ background }}"
sidebar_title = "{{ blue }}"
sidebar_border = "{{ background }}"
sidebar_border_active = "{{ accent }}"
sidebar_item_selected_fg = "{{ accent }}"
sidebar_item_selected_bg = "{{ selection }}"
sidebar_divider = "{{ muted }}"

modal_fg = "{{ foreground }}"
modal_bg = "{{ background }}"
modal_border_active = "{{ accent }}"
modal_cancel_fg = "{{ darker_background }}"
modal_cancel_bg = "{{ red }}"
modal_confirm_fg = "{{ darker_background }}"
modal_confirm_bg = "{{ green }}"

help_menu_hotkey = "{{ cyan }}"
help_menu_title = "{{ accent }}"

cursor = "{{ cursor }}"
correct = "{{ green }}"
error = "{{ red }}"
hint = "{{ cyan }}"
cancel = "{{ red }}"
