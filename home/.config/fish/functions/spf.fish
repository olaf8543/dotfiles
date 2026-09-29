# superfile wrapper, cds the shell when I quit with Q (cd_quit) but not with q
function spf
    set lastdir_file (command spf path-list --lastdir-file)
    rm -f -- $lastdir_file

    # bat's ansi theme uses the terminal palette, which follows the omarchy theme
    BAT_THEME=ansi command spf $argv

    # spf writes the file as: cd '<path>', with ' escaped as '\''
    if read -z line <$lastdir_file 2>/dev/null
        rm -f -- $lastdir_file
        set dir (string replace -r "^cd '(.*)'\$" '$1' -- (string trim -- $line))
        set dir (string replace -a "'\\''" "'" -- $dir)
        if test -d "$dir"; and test "$dir" != "$PWD"
            builtin cd -- $dir
        end
    end
end
