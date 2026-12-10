#!/usr/bin/env bash
# Remove omniroute-podman helpers from the current user's home.
#
#   ./uninstall.sh         remove scripts/units/wrapper; keep container + data
#   ./uninstall.sh --purge also stop/remove the container and delete its data volume
set -euo pipefail

PURGE=0
for arg in "$@"; do
  case "$arg" in
    --purge) PURGE=1 ;;
    -h|--help)
      sed -n '2,6p' "$0"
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

systemctl --user disable --now omniroute-idle.timer >/dev/null 2>&1 || true
rm -f "$UNIT_DIR/omniroute-idle.service" "$UNIT_DIR/omniroute-idle.timer"
systemctl --user daemon-reload 2>/dev/null || true

rm -f "$BIN_DIR/omniroute-up" "$BIN_DIR/omniroute-down" "$BIN_DIR/omniroute-idle-check"
rm -f "$FISH_DIR/opencode.fish"

if [ "$PURGE" = "1" ]; then
  if command -v podman >/dev/null 2>&1; then
    podman rm -f "$NAME" >/dev/null 2>&1 || true
    podman volume rm "$VOLUME" >/dev/null 2>&1 || true
    echo "purged container '$NAME' and volume '$VOLUME'"
  fi
else
  echo "kept container/data volume (use --purge to remove)"
fi

echo "uninstalled omniroute-podman helpers"
