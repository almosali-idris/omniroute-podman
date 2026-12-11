#!/usr/bin/env bash
# Remove the local agent stack helpers from the current user's home.
#
#   ./uninstall.sh         remove scripts/units/wrappers/plugin; keep containers + data
#   ./uninstall.sh --purge also remove the containers, data volumes and Hindsight key file
set -euo pipefail

PURGE=0
for arg in "$@"; do
  case "$arg" in
    --purge) PURGE=1 ;;
    -h|--help)
      cat <<'USAGE'
Usage: ./uninstall.sh [--purge]
  --purge  also remove the containers, data volumes and Hindsight key file
USAGE
      exit 0
      ;;
    *)
      echo "uninstall: unknown option: $arg" >&2
      exit 2
      ;;
  esac
done

BIN_DIR="$HOME/.local/bin"
UNIT_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"
FISH_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/fish/functions"
NAME="${OMNIROUTE_NAME:-omniroute}"
VOLUME="${OMNIROUTE_VOLUME:-${NAME}-data}"
HS_NAME="${HINDSIGHT_NAME:-hindsight}"
HS_VOLUME="${HINDSIGHT_VOLUME:-${HS_NAME}-data}"
HS_ENV="${HINDSIGHT_ENV_FILE:-${XDG_CONFIG_HOME:-$HOME/.config}/hindsight/omniroute.env}"
OC_CONFIG="${XDG_CONFIG_HOME:-$HOME/.config}/opencode/opencode.json"

systemctl --user disable --now omniroute-idle.timer >/dev/null 2>&1 || true
rm -f "$UNIT_DIR/omniroute-idle.service" "$UNIT_DIR/omniroute-idle.timer"
systemctl --user daemon-reload 2>/dev/null || true

rm -f "$BIN_DIR/omniroute-up" "$BIN_DIR/omniroute-down" "$BIN_DIR/omniroute-idle-check"
rm -f "$BIN_DIR/hindsight-up" "$BIN_DIR/hindsight-down" "$BIN_DIR/stack-idle-check"
rm -f "$FISH_DIR/opencode.fish"
rm -f "$HOME/.bashrc.d/opencode.sh"
rm -f "${XDG_CONFIG_HOME:-$HOME/.config}/opencode-agent-stack/opencode.bash"
rm -rf "${XDG_CONFIG_HOME:-$HOME/.config}/opencode-agent-stack"
rm -f "${XDG_CONFIG_HOME:-$HOME/.config}/omniroute-podman/opencode.bash"
rm -rf "${XDG_CONFIG_HOME:-$HOME/.config}/omniroute-podman"
for marker in opencode-agent-stack omniroute-podman; do
  if [ -f "$HOME/.bashrc" ] && grep -qF "# >>> $marker >>>" "$HOME/.bashrc"; then
    sed -i "/^# >>> $marker >>>$/,/^# <<< $marker <<<$/d" "$HOME/.bashrc"
  fi
done

# Remove the Hindsight plugin entry and its client config.
if [ -f "$OC_CONFIG" ] && grep -q 'hindsight-coding-agents' "$OC_CONFIG"; then
  if command -v jq >/dev/null 2>&1; then
    cp "$OC_CONFIG" "$OC_CONFIG.opencode-agent-stack.bak"
    tmp=$(mktemp)
    if jq '.plugins = ((.plugins // []) | map(select(test("hindsight-coding-agents") | not)))
           | if (.plugins | length) == 0 then del(.plugins) else . end' \
      "$OC_CONFIG" >"$tmp"; then
      mv "$tmp" "$OC_CONFIG"
      echo "removed Hindsight plugin from $OC_CONFIG (backup: $OC_CONFIG.opencode-agent-stack.bak)"
    else
      rm -f "$tmp"
      echo "could not edit $OC_CONFIG; remove the hindsight-coding-agents entry manually" >&2
    fi
  else
    echo "remove the hindsight-coding-agents entry from $OC_CONFIG manually"
  fi
fi
rm -f "$HOME/.hindsight/coding-agent.json"

if [ "$PURGE" = "1" ]; then
  if command -v podman >/dev/null 2>&1; then
    podman rm -f "$NAME" "$HS_NAME" >/dev/null 2>&1 || true
    podman volume rm "$VOLUME" "$HS_VOLUME" >/dev/null 2>&1 || true
    rm -f "$HS_ENV"
    echo "purged containers '$NAME'/'$HS_NAME', volumes '$VOLUME'/'$HS_VOLUME', and $HS_ENV"
  fi
else
  echo "kept containers/data volumes and $HS_ENV (use --purge to remove)"
fi

echo "uninstalled opencode-agent-stack helpers"
