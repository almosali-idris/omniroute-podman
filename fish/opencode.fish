function opencode --description 'Ensure OmniRoute is running, then launch OpenCode'
    command timeout 20 $HOME/.local/bin/omniroute-up >/dev/null 2>&1
    command opencode $argv
end
