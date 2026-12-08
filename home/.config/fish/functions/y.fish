# yazi wrapper. Quitting with Q cds the shell to where yazi was; quitting with q
# leaves it alone. keymap.toml maps q to `quit --no-cwd-file`, so only Q writes
# the file read here.
function y
    set cwd_file (mktemp -t yazi-cwd.XXXXXX)
    command yazi $argv --cwd-file=$cwd_file

    if read -z dir <$cwd_file; and test -d "$dir"; and test "$dir" != "$PWD"
        builtin cd -- $dir
    end
    rm -f -- $cwd_file
end
