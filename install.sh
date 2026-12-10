#!/usr/bin/env bash
# Install omniroute-podman helpers into the current user's home.
#
#   ./install.sh            install/update files and enable the idle timer
#   ./install.sh --start    also pull+start OmniRoute now
#   ./install.sh --no-fish  skip the fish opencode wrapper
set -euo pipefail

START=0
INSTALL_FISH=1
for arg in "$@"; do
  case "$arg" in
    --start) START=1 ;;
    --no-fish) INSTALL_FISH=0 ;;
    -h|--help)
      sed -n '2,8p' "$0"
      exit 0
      ;;
    *)
      echo "install: unknown option: $arg" >&2
      exit 2
      ;;
  esac
done

SRC="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
BIN_DIR="$HOME/.local/bin"
UNIT_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"
FISH_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/fish/functions"
NAME="${OMNIROUTE_NAME:-omniroute}"

need() {
  command -v "$1" >/dev/null 2>&1 || { echo "install: missing required command: $1" >&2; exit 1; }
}

need podman
need systemctl
need ss
need awk

mkdir -p "$BIN_DIR" "$UNIT_DIR"

install -m 0755 "$SRC/bin/omniroute-up" "$BIN_DIR/omniroute-up"
install -m 0755 "$SRC/bin/omniroute-down" "$BIN_DIR/omniroute-down"
install -m 0755 "$SRC/bin/omniroute-idle-check" "$BIN_DIR/omniroute-idle-check"
install -m 0644 "$SRC/systemd/omniroute-idle.service" "$UNIT_DIR/omniroute-idle.service"
install -m 0644 "$SRC/systemd/omniroute-idle.timer" "$UNIT_DIR/omniroute-idle.timer"

if [ "$INSTALL_FISH" = "1" ]; then
  mkdir -p "$FISH_DIR"
  install -m 0644 "$SRC/fish/opencode.fish" "$FISH_DIR/opencode.fish"
  echo "installed fish wrapper: $FISH_DIR/opencode.fish"
fi

systemctl --user daemon-reload
systemctl --user enable --now omniroute-idle.timer

echo "installed: $BIN_DIR/omniroute-{up,down,idle-check}"
echo "enabled:   omniroute-idle.timer ($(systemctl --user is-enabled omniroute-idle.timer 2>/dev/null || true))"

if [ "$START" = "1" ]; then
  echo "starting $NAME ..."
  "$BIN_DIR/omniroute-up"
  for _ in $(seq 1 40); do
    if curl -fsS --max-time 2 "http://127.0.0.1:${OMNIROUTE_PORT:-20128}/healthz" >/dev/null 2>&1; then
      echo "health: ok (http://127.0.0.1:${OMNIROUTE_PORT:-20128}/healthz)"
      break
    fi
    sleep 2
  done
fi

echo
echo "Next: run 'opencode' (fish) or 'omniroute-up' then open http://127.0.0.1:${OMNIROUTE_PORT:-20128}/dashboard"
