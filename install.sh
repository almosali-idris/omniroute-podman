#!/usr/bin/env bash
# Install the local OpenCode agent stack (OmniRoute + Hindsight) helpers.
#
#   ./install.sh            install/update files and enable the idle timer
#   ./install.sh --start    also start the stack now (Hindsight once configured)
#   ./install.sh --no-fish  skip the fish opencode wrapper
#   ./install.sh --no-bash  skip the bash opencode wrapper
set -euo pipefail

START=0
INSTALL_FISH=1
INSTALL_BASH=1
for arg in "$@"; do
  case "$arg" in
    --start) START=1 ;;
    --no-fish) INSTALL_FISH=0 ;;
    --no-bash) INSTALL_BASH=0 ;;
    -h|--help)
      cat <<'USAGE'
Usage: ./install.sh [--start] [--no-fish] [--no-bash]
  --start     start OmniRoute now, and Hindsight once it is configured
  --no-fish   skip the fish opencode wrapper
  --no-bash   skip the bash opencode wrapper
USAGE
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
HS_NAME="${HINDSIGHT_NAME:-hindsight}"
HS_ENV_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/hindsight"
HS_ENV="${HINDSIGHT_ENV_FILE:-$HS_ENV_DIR/omniroute.env}"

need() {
  command -v "$1" >/dev/null 2>&1 || { echo "install: missing required command: $1" >&2; exit 1; }
}

need podman
need systemctl
need ss
need awk
need curl

mkdir -p "$BIN_DIR" "$UNIT_DIR"

install -m 0755 "$SRC/bin/omniroute-up" "$BIN_DIR/omniroute-up"
install -m 0755 "$SRC/bin/omniroute-down" "$BIN_DIR/omniroute-down"
install -m 0755 "$SRC/bin/omniroute-idle-check" "$BIN_DIR/omniroute-idle-check"
install -m 0755 "$SRC/bin/hindsight-up" "$BIN_DIR/hindsight-up"
install -m 0755 "$SRC/bin/hindsight-down" "$BIN_DIR/hindsight-down"
install -m 0755 "$SRC/bin/stack-idle-check" "$BIN_DIR/stack-idle-check"
install -m 0644 "$SRC/systemd/omniroute-idle.service" "$UNIT_DIR/omniroute-idle.service"
install -m 0644 "$SRC/systemd/omniroute-idle.timer" "$UNIT_DIR/omniroute-idle.timer"

if [ "$INSTALL_FISH" = "1" ]; then
  mkdir -p "$FISH_DIR"
  install -m 0644 "$SRC/fish/opencode.fish" "$FISH_DIR/opencode.fish"
  echo "installed fish wrapper: $FISH_DIR/opencode.fish"
fi

if [ "$INSTALL_BASH" = "1" ]; then
  BASHRC="$HOME/.bashrc"
  if [ -f "$BASHRC" ] && grep -q '\.bashrc\.d' "$BASHRC"; then
    # This user's bashrc already sources ~/.bashrc.d/*.
    mkdir -p "$HOME/.bashrc.d"
    install -m 0644 "$SRC/bash/opencode.bash" "$HOME/.bashrc.d/opencode.sh"
    echo "installed bash wrapper: $HOME/.bashrc.d/opencode.sh"
  else
    BASH_FUNC_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/opencode-agent-stack"
    mkdir -p "$BASH_FUNC_DIR"
    install -m 0644 "$SRC/bash/opencode.bash" "$BASH_FUNC_DIR/opencode.bash"
    touch "$BASHRC"
    # Migrate the source block written by the old repo name, if present.
    if grep -qF '# >>> omniroute-podman >>>' "$BASHRC"; then
      sed -i '/^# >>> omniroute-podman >>>$/,/^# <<< omniroute-podman <<<$/d' "$BASHRC"
      rm -rf "${XDG_CONFIG_HOME:-$HOME/.config}/omniroute-podman"
      echo "migrated old omniroute-podman bashrc block"
    fi
    if ! grep -qF '# >>> opencode-agent-stack >>>' "$BASHRC"; then
      cp -n "$BASHRC" "$BASHRC.opencode-agent-stack.bak" 2>/dev/null || true
      {
        echo
        echo '# >>> opencode-agent-stack >>>'
        echo '[ -f "${XDG_CONFIG_HOME:-$HOME/.config}/opencode-agent-stack/opencode.bash" ] && . "${XDG_CONFIG_HOME:-$HOME/.config}/opencode-agent-stack/opencode.bash"'
        echo '# <<< opencode-agent-stack <<<'
      } >>"$BASHRC"
      echo "added opencode-agent-stack source block to $BASHRC"
    fi
    echo "installed bash wrapper: $BASH_FUNC_DIR/opencode.bash"
  fi
fi

# Hindsight reads its LLM settings from this file. Never put the key in git.
mkdir -p "$HS_ENV_DIR"
chmod 700 "$HS_ENV_DIR" 2>/dev/null || true
if [ ! -f "$HS_ENV" ]; then
  (
    umask 077
    cat >"$HS_ENV" <<'EOF'
# Hindsight LLM settings. Keep this file private: chmod 600.
# Create an OmniRoute API key at http://127.0.0.1:20128/dashboard.
HINDSIGHT_API_LLM_PROVIDER=openai
HINDSIGHT_API_LLM_BASE_URL=http://127.0.0.1:20128/v1
HINDSIGHT_API_LLM_MODEL=REPLACE_ME
HINDSIGHT_API_LLM_API_KEY=REPLACE_ME
# Gemini-style models think by default; keep extraction fast.
HINDSIGHT_API_LLM_REASONING_EFFORT=none
HINDSIGHT_API_LLM_TIMEOUT=300
EOF
  )
  chmod 600 "$HS_ENV"
  echo "created Hindsight config: $HS_ENV (set the model and key)"
else
  chmod 600 "$HS_ENV" 2>/dev/null || true
fi

systemctl --user daemon-reload
systemctl --user enable --now omniroute-idle.timer

if ! command -v node >/dev/null 2>&1; then
  echo "note: 'node' not found; Hindsight's git-history seeding will be skipped" >&2
  echo "      install Node 22 and re-run, or ignore if you don't need it." >&2
fi

echo "installed: $BIN_DIR/{omniroute-{up,down,idle-check},hindsight-{up,down},stack-idle-check}"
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

  if grep -q 'REPLACE_ME' "$HS_ENV" 2>/dev/null; then
    echo "hindsight: set the model and key in $HS_ENV first; skipping start"
  else
    echo "starting $HS_NAME ..."
    "$BIN_DIR/hindsight-up"
    for _ in $(seq 1 60); do
      if curl -fsS --max-time 2 "http://127.0.0.1:${HINDSIGHT_PORT:-8888}/health" >/dev/null 2>&1; then
        echo "health: ok (http://127.0.0.1:${HINDSIGHT_PORT:-8888}/health)"
        break
      fi
      sleep 2
    done
  fi
fi

echo
echo "Next: run 'opencode' (fish/bash) or '$BIN_DIR/hindsight-up', then open"
echo "      OmniRoute: http://127.0.0.1:${OMNIROUTE_PORT:-20128}/dashboard"
echo "      Hindsight: http://127.0.0.1:${HINDSIGHT_UI_PORT:-9999}"
