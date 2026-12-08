if status is-interactive
    set -g fish_greeting

    # Aliases
    source ~/.config/fish/functions/fzf_helper.fish
    source ~/.config/fish/functions/conditional_fetch.fish
    alias e y # y.fish cds on Q, not on q
    source ~/.config/fish/functions/zoxide.fish
    source ~/.config/fish/functions/gcrun.fish

    fish_vi_key_bindings

    alias fetch fastfetch
    alias sF "__fzf_helper f \"bat --color=always --line-range :500 {}\" \"nvim\" ~"
    alias sf "__fzf_helper f \"bat --color=always --line-range :500 {}\" \"nvim\" ."
    alias sE "__fzf_helper d \"tree -C\" \"spf\" ~"
    alias se "__fzf_helper d \"tree -C\" \"spf\" ."
    alias pf "__fzf_helper f \"bat --color=always --line-range :500 {}\" \"bat\" ."
    # alias cd z
    alias cds zi
    alias cdS "__fzf_helper d \"tree -C\" \"z\" ~"
    alias cdh "__fzf_helper d \"tree -C\" \"z\" ."
    alias clear "command clear && _conditional_fetch"
    alias ls "eza --icons --group-directories-first"
    alias la "ls -lha"
    alias lt "eza --tree --level=2 --icons --git"
    alias lta "lt --long -a"
    alias lg lazygit # lazy ahh mf
    alias ghd gh-dash # lazy ahh mf
    alias cc "claude --dangerously-skip-permissions --system-prompt-file $HOME/.claude/minimal-system-prompt.md" # lazy ahh mf; minimal prompt trial

    # Abbreviations

    #PATH variables
    #Most of these are done in my zshrc because its my system shell
    export DEBUGINFOD_URLS="https://debuginfod.archlinux.org"
    fish_add_path ~/scripts/
    fish_add_path ~/dotfiles/scripts/

    # fzf colors track the active Omarchy theme; the file is regenerated
    # from ~/.config/omarchy/themed/fzf.opts.tpl on every theme change.
    set -l omarchy_fzf_opts ~/.local/state/omarchy/current/theme/fzf.opts
    test -f $omarchy_fzf_opts; and set -gx FZF_DEFAULT_OPTS_FILE $omarchy_fzf_opts

    zoxide init fish | source
    starship init fish | source
    _conditional_fetch
end

# Added by LM Studio CLI (lms)
set -gx PATH $PATH /home/oh/.lmstudio/bin
# End of LM Studio CLI section

# Added by Antigravity CLI installer
set -gx PATH "/home/oh/.local/bin" $PATH
