# Bash wrapper for OpenCode: start OmniRoute, then run the real binary.
#
# install.sh sources this from ~/.bashrc (or drops it in ~/.bashrc.d/).
# `command opencode` bypasses this function, so it cannot recurse.
opencode() {
  timeout 20 "$HOME/.local/bin/omniroute-up" >/dev/null 2>&1
  command opencode "$@"
}
