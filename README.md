# opencode-agent-stack

Rootless Podman helpers that give [OpenCode](https://opencode.ai) a local stack:

- **[OmniRoute](https://github.com/cheaper-inference/OmniRoute)** — an OpenAI-compatible gateway to your model providers.
- **[Hindsight](https://github.com/hindsightai/hindsight)** — long-term agent memory, one bank per git repo.

Both start when you launch OpenCode and stop when nothing is using them. Everything stays on loopback.

This repo holds scripts and systemd user units; it does **not** vendor either project. Both run from published container images with their data in Podman volumes.

## Architecture

```
OpenCode (Bun) ──Hindsight plugin──▶ 127.0.0.1:8888  Hindsight API ──▶ 127.0.0.1:20128/v1  OmniRoute ──▶ providers
                                           │
                                           ├── embedded Postgres  (hindsight-data volume)
                                           └── 127.0.0.1:9999     (Hindsight web UI)
```

Hindsight uses OmniRoute for the LLM calls that extract and consolidate memories. The memories themselves stay in the `hindsight-data` volume.

## What it does

- **`hindsight-up`** — starts OmniRoute, then Hindsight. Idempotent and lock-protected. On first use it pulls the ~2 GB Hindsight image in a detached systemd unit, so launching OpenCode is never blocked.
- **`hindsight-down`** — stops Hindsight (`--remove` also removes the container; the data volume is kept).
- **`omniroute-up` / `omniroute-down`** — the same for OmniRoute.
- **`stack-idle-check` + systemd user timer** — every 30 s, stops the stack once it has been idle. Threshold: 5 minutes while Hindsight is running (so consolidation can finish), otherwise 2 minutes.
- **`fish/opencode.fish` and `bash/opencode.bash`** — wrappers that run `hindsight-up` (20 s cap) and then exec the real `opencode`. `command opencode` is used, so they do not recurse. The bash wrapper is sourced from `~/.bashrc` (or `~/.bashrc.d/`).
- **Per-repo memory** — the Hindsight plugin's default bank is `{harness}::{gitProject}`. One server, one bank per repository.

### "In use" means

The stack stays alive when either is true:

1. an **interactive OpenCode client** is running (`opencode`, `opencode -c`, `opencode run …`), or
2. a **user client** (a browser tab, a host-side tool) holds an established connection to ports `20128`, `20131`, `20132` (OmniRoute) or `8888`, `9999` (Hindsight).

The stack's own loopback traffic does not count: Hindsight keeps a keep-alive to OmniRoute, the plugin connects to the Hindsight API, and the UI proxies requests. Counting those would keep the stack alive forever.

The persistent background server **`opencode serve --service`** is intentionally ignored; it never exits when the TUI closes.

An open dashboard/UI tab keeps the stack alive. Close the tab when you want the idle timer to reclaim memory.

Hindsight may still be extracting, consolidating, or refreshing pages when the last client closes. The idle checker asks its API for `pending`/`processing` operations and defers the stop until they finish, up to `HINDSIGHT_BUSY_MAX_SECONDS` (default 1800).

## Requirements

- Linux with **Podman** (rootless; tested with 6.x)
- **systemd --user** (for the idle timer)
- `bash`, `awk`, `ss` (`iproute2`), `curl`, `flock` (`util-linux`)
- **fish** and/or **bash** optional (for the `opencode` wrappers)
- OpenCode available on your `PATH`
- **Node 22+** optional — Hindsight's plugin uses `node` for git-history seeding; without it that one feature is skipped

No Docker daemon, no root, no `podman-docker`.

## Install

```sh
git clone https://github.com/almosali-idris/opencode-agent-stack.git
cd opencode-agent-stack
./install.sh            # install scripts + enable the idle timer
./install.sh --start    # also start the stack now
```

`install.sh` copies files into `~/.local/bin`, `~/.config/systemd/user` and `~/.config/fish/functions`, creates `~/.config/hindsight/omniroute.env` (0600), and enables `omniroute-idle.timer`. Safe to re-run.

```sh
./install.sh --no-fish   # don't install the fish wrapper
./install.sh --no-bash   # don't install the bash wrapper
```

Open a new shell (or `source ~/.bashrc`) after installing the bash wrapper.

## Hindsight setup

### 1. Give Hindsight a model

Create an API key in the OmniRoute dashboard, then edit `~/.config/hindsight/omniroute.env`:

```sh
HINDSIGHT_API_LLM_PROVIDER=openai
HINDSIGHT_API_LLM_BASE_URL=http://127.0.0.1:20128/v1
HINDSIGHT_API_LLM_MODEL=<a model OmniRoute serves>
HINDSIGHT_API_LLM_API_KEY=<your OmniRoute key>

# Recommended for Gemini-style models behind OmniRoute. Without this, a single
# retain can spend ~60k thinking tokens and take minutes.
HINDSIGHT_API_LLM_REASONING_EFFORT=none
HINDSIGHT_API_LLM_TIMEOUT=300
```

Keep the file `chmod 600`. It is outside git and `--purge` removes it.

Use `HINDSIGHT_API_LLM_PROVIDER=openai` even when OmniRoute's upstream model is Gemini or Anthropic: OmniRoute exposes an OpenAI-compatible endpoint, so Hindsight must speak that wire format. The model must be one the API key allows — `curl -H "Authorization: Bearer $KEY" http://127.0.0.1:20128/v1/models` lists them. After editing this file, run `hindsight-up --recreate`.

Hindsight sends session content to that model for fact extraction. If you want that to stay local too, point OmniRoute at a local model.

### 2. Enable the OpenCode plugin

Add the plugin to `~/.config/opencode/opencode.json`:

```json
{
  "plugins": [
    "superpowers@git+https://github.com/obra/superpowers.git",
    "@vectorize-io/hindsight-coding-agents@0.9.1"
  ]
}
```

And point it at the local server in `~/.hindsight/coding-agent.json`:

```json
{ "serverMode": "self-hosted", "apiUrl": "http://127.0.0.1:8888" }
```

Restart OpenCode so the plugin loads. Banks are created per repo on first use.

## Usage

```sh
hindsight-up               # start OmniRoute + Hindsight
hindsight-up --recreate    # replace the container after config changes (data kept)
hindsight-down             # stop Hindsight (data kept)
hindsight-down --remove    # remove the container (data volume kept)

omniroute-up / omniroute-down
opencode                   # fish/bash: starts the stack, then OpenCode
```

- Hindsight API: <http://127.0.0.1:8888> (`/health`, `/docs`)
- Hindsight UI: <http://127.0.0.1:9999>
- OmniRoute dashboard: <http://127.0.0.1:20128/dashboard>
- OmniRoute health: `curl http://127.0.0.1:20128/healthz`

The first Hindsight start pulls `ghcr.io/vectorize-io/hindsight:latest` (1.3.1 at the time of writing; ~2 GB compressed, ~4.7 GB on disk) in the background. This install resolved to `ghcr.io/vectorize-io/hindsight@sha256:ca6b4698ea4ce9f1df45cd539fa3f558939ac4a6e6917af0f4c5c0603ec94272` (linux/amd64). Check progress with:

```sh
systemctl --user status hindsight-install.service
tail -f ~/.local/state/hindsight/install.log
```

## Configuration

Override via environment variables (scripts) or a systemd drop-in (timer).

### OmniRoute

| Variable | Default | Purpose |
|---|---|---|
| `OMNIROUTE_IMAGE` | `mirror.gcr.io/cheaperinference/omniroute:3.8.55` | Container image |
| `OMNIROUTE_NAME` | `omniroute` | Container name |
| `OMNIROUTE_VOLUME` | `<name>-data` | Volume for `/app/data` |
| `OMNIROUTE_PORT` | `20128` | App port (host networking) |
| `OMNIROUTE_MEMORY_MB` | `2048` | Node heap hint |
| `OMNIROUTE_MEMORY_LIMIT` | `3g` | Podman memory limit |
| `OMNIROUTE_IDLE_SECONDS` | `120` | Idle grace when Hindsight is not running |
| `OMNIROUTE_ACTIVE_PORTS` | `20128,20131,20132` | Ports that count as "dashboard in use" |

### Hindsight

| Variable | Default | Purpose |
|---|---|---|
| `HINDSIGHT_IMAGE` | `ghcr.io/vectorize-io/hindsight:latest` | Container image |
| `HINDSIGHT_NAME` | `hindsight` | Container name |
| `HINDSIGHT_VOLUME` | `<name>-data` | Volume for `/home/hindsight/.pg0` |
| `HINDSIGHT_PORT` | `8888` | API port (host networking) |
| `HINDSIGHT_UI_PORT` | `9999` | Web UI port |
| `HINDSIGHT_MEMORY_LIMIT` | `3g` | Podman memory limit |
| `HINDSIGHT_SHM_SIZE` | `1g` | `/dev/shm` size for Postgres |
| `HINDSIGHT_STOP_TIMEOUT` | `75` | Graceful stop seconds |
| `HINDSIGHT_IDLE_SECONDS` | `300` | Idle grace while Hindsight is running |
| `HINDSIGHT_BUSY_MAX_SECONDS` | `1800` | Max extra wait for in-flight Hindsight work |
| `HINDSIGHT_ENV_FILE` | `~/.config/hindsight/omniroute.env` | LLM settings (secret) |

LLM settings (`HINDSIGHT_API_LLM_*`) are read from that env file, not the shell. In particular `REASONING_EFFORT=none` and `TIMEOUT=300` keep Gemini-backed extraction fast and tolerant of gateway pacing.

Change the idle windows for the timer:

```sh
systemctl --user edit omniroute-idle.service
# [Service]
# Environment=HINDSIGHT_IDLE_SECONDS=600
systemctl --user daemon-reload
```

Debug idle detection:

```sh
OMNIROUTE_IDLE_DEBUG=1 stack-idle-check
```

## Security notes

- Both containers use `--network=host` but bind loopback only: OmniRoute `127.0.0.1:20128`, Hindsight `127.0.0.1:8888`/`:9999`. Verify with `ss -ltnp`.
- `~/.config/hindsight/omniroute.env` holds the OmniRoute key. It is created `0600` and is never in git.
- The volumes (`omniroute-data`, `hindsight-data`) hold credentials and memories. Treat them like a password store. `uninstall.sh` keeps them unless you pass `--purge`.
- OmniRoute's dashboard is protected by its own password; its API requires a key when `REQUIRE_API_KEY=true`.

## Troubleshooting

**`podman pull` fails with `403` from Docker Hub**

Some networks block Docker Hub blob downloads. The default OmniRoute image uses the Google mirror. For Docker Hub directly, set `OMNIROUTE_IMAGE=docker.io/cheaperinference/omniroute:3.8.55`.

**Hindsight says the LLM is unreachable**

Start OmniRoute first (`omniroute-up`), check `curl http://127.0.0.1:20128/healthz`, and confirm the key/model in `~/.config/hindsight/omniroute.env`. The key must be a real OmniRoute API key, not `REPLACE_ME`. Use `HINDSIGHT_API_LLM_PROVIDER=openai` even for Gemini/Anthropic upstreams. A `403 permission_denied Model ... is not allowed for this API key` means the key has a model allowlist — use an id from `/v1/models`. Run `hindsight-up --recreate` after editing the env file.

A startup warning like `LLM connection verification failed ... no answer within 10s` is common on a cold Gemini call; the server still starts and real operations retry. Confirm with a dry run:

```sh
curl -sS -X POST -H 'content-type: application/json' \
  -d '{"content":"test fact","context":"health check"}' \
  http://127.0.0.1:8888/v1/default/banks/<bank>/memories/dry-run-extract
```

**Changing the env file has no effect**

Container environment is baked in at creation. Run `hindsight-up --recreate` (the `hindsight-data` volume is kept).

**Retain takes minutes or burns huge thinking-token counts**

Gemini 3 models think by default; OmniRoute reports tens of thousands of `thoughts_tokens` and a one-fact retain can exceed the 120 s default. Set `HINDSIGHT_API_LLM_REASONING_EFFORT=none` and `HINDSIGHT_API_LLM_TIMEOUT=300` in the env file, then `hindsight-up --recreate`. With both, a small retain drops to single-digit seconds.

**Hindsight container exits at startup**

Check `podman logs hindsight`. The first start runs Postgres migrations and loads models; give it a minute. The `hindsight-data` volume must be a named volume (the default), not a bind mount on a filesystem that breaks the image's UID 1000 ownership.

**`hindsight_*` tools do not appear in OpenCode**

Confirm the plugin is listed under `plugins` (not the deprecated `plugin` key), restart OpenCode fully, and check `~/.hindsight/coding-agent.json`. OpenCode v2 loads plugins at startup.

**Memory is per repo and a new repo is empty**

That is expected. Banks are keyed by the git project. Commit or initialise the repo so the plugin can resolve it.

**The stack never auto-stops**

An open dashboard or Hindsight UI tab keeps it alive. Close it, then wait. Confirm the timer:

```sh
systemctl --user list-timers omniroute-idle.timer
OMNIROUTE_IDLE_DEBUG=1 stack-idle-check
```

**Reset all memory**

Destructive:

```sh
hindsight-down --remove
podman volume rm hindsight-data
```

The next launch recreates an empty database.

## Uninstall

```sh
./uninstall.sh          # remove helpers/timer/plugin; keep containers + data
./uninstall.sh --purge  # also remove containers, volumes and the Hindsight key file
```

## License

[MIT](LICENSE)
