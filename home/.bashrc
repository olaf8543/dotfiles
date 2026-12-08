# Omarchy environment (OMARCHY_PATH + PATH), needed even for non-interactive shells
[[ -r /usr/share/omarchy/default/bash/env-bootstrap ]] && source /usr/share/omarchy/default/bash/env-bootstrap

# If not running interactively, don't do anything else (leave this above the rc source)
[[ $- != *i* ]] && return

# All the default Omarchy aliases and functions
# (don't mess with these directly, just overwrite them here!)
source "$OMARCHY_PATH/default/bash/rc"

# Add your own exports, aliases, and functions here.
#
# Make an alias for invoking commands you use constantly
# alias p='python'

. "$HOME/.local/share/../bin/env"
. "$HOME/.cargo/env"

# fzf colors track the active Omarchy theme; the file is regenerated from
# ~/.config/omarchy/themed/fzf.opts.tpl on every theme change.
omarchy_fzf_opts="$HOME/.local/state/omarchy/current/theme/fzf.opts"
[[ -f $omarchy_fzf_opts ]] && export FZF_DEFAULT_OPTS_FILE="$omarchy_fzf_opts"
unset omarchy_fzf_opts


# Added by Antigravity CLI installer
export PATH="/home/oh/.local/bin:$PATH"

if command -v wt >/dev/null 2>&1; then eval "$(command wt config shell init bash)"; fi
