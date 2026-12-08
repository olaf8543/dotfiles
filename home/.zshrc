
. "$HOME/.local/share/../bin/env"


# Added by Antigravity CLI installer
export PATH="/home/oh/.local/bin:$PATH"

if command -v wt >/dev/null 2>&1; then eval "$(command wt config shell init zsh)"; fi
