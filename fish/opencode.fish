function opencode --description 'Ensure the local agent stack is running, then launch OpenCode'
    command timeout 20 $HOME/.local/bin/hindsight-up >/dev/null 2>&1
    command opencode $argv
end
