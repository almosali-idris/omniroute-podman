# omniroute-podman

Small, rootless helpers to run [OmniRoute](https://github.com/diegosouzapw/OmniRoute) as a Podman container, start it automatically when you launch OpenCode, and stop it when neither OpenCode nor the OmniRoute dashboard is in use.

This repo holds the scripts and systemd user units; it does **not** vendor OmniRoute itself. OmniRoute runs from its published container image and stores its data in a Podman volume.

## What it does

- **`omniroute-up`** — ensures the `omniroute` container exists and is running (idempotent, lock-protected). It resets the idle clock so a fresh OpenCode launch keeps the gateway alive.
- **`omniroute-down`** — stops the container (`--remove` also removes the container; data volume is kept unless you remove it explicitly).
- **`fish/opencode.fish` and `bash/opencode.bash`** — shell wrappers that run `omniroute-up` (with a 20 s cap) and then exec the real `opencode` binary. `command opencode` is used, so they do not recurse. The bash wrapper is sourced from `~/.bashrc` (or dropped into `~/.bashrc.d/` if you use that).
- **`omniroute-idle-check` + systemd user timer** — every 30 s, stops OmniRoute after it has been idle for 2 minutes (default).

### "In use" means

OmniRoute is considered active when either is true:

1. an **interactive OpenCode client** is running (`opencode`, `opencode -c`, `opencode run …`), or
2. anything holds an established connection to the OmniRoute ports (`20128`, `20131`, `20132` by default) — this keeps the dashboard alive while you use it.

The persistent background server **`opencode serve --service`** is intentionally ignored. OpenCode keeps that server running across TUI sessions, so counting it would mean OmniRoute never stops.

An open dashboard tab keeps OmniRoute alive (it holds a connection). Close the tab when you want the idle timer to reclaim memory.

## Requirements

- Linux with **Podman** (rootless works; tested with Podman 6.x)
- **systemd --user** (for the idle timer)
- `bash`, `awk`, `ss` (`iproute2`), `curl`
- **fish** and/or **bash** optional (for the `opencode` auto-start wrappers)
- OpenCode available on your `PATH` (the wrapper calls `command opencode`)

No Docker daemon, no root, no `podman-docker` package required.

## Install

```sh
git clone https://github.com/almosali-idris/omniroute-podman.git
cd omniroute-podman
./install.sh            # install scripts + enable idle timer
./install.sh --start    # also pull/start OmniRoute now
```

`install.sh` copies files into `~/.local/bin`, `~/.config/systemd/user`, and `~/.config/fish/functions`, then enables `omniroute-idle.timer`. It is safe to re-run.

Useful options:

```sh
./install.sh --no-fish   # don't install the fish opencode wrapper
./install.sh --no-bash   # don't install the bash opencode wrapper
```

Open a new shell (or `source ~/.bashrc`) after installing the bash wrapper.

## Usage

```sh
omniroute-up               # start/create the container if needed
omniroute-down             # stop it (data kept)
omniroute-down --remove    # stop and remove the container (data volume kept)

opencode                   # fish/bash: starts OmniRoute, then launches OpenCode
```

Dashboard: <http://127.0.0.1:20128/dashboard> (set a password on first visit).  
Health: `curl http://127.0.0.1:20128/healthz`

## Configuration

Defaults match a working local setup. Override via environment variables (for scripts) or a systemd drop-in (for the timer).

| Variable | Default | Purpose |
|---|---:|---|
| `OMNIROUTE_IMAGE` | `mirror.gcr.io/cheaperinference/omniroute:3.8.55` | Container image to run |
| `OMNIROUTE_NAME` | `omniroute` | Container name |
| `OMNIROUTE_VOLUME` | `<name>-data` | Podman volume for `/app/data` |
| `OMNIROUTE_PORT` | `20128` | App port (host networking) |
| `OMNIROUTE_MEMORY_MB` | `2048` | Node heap hint passed to OmniRoute |
| `OMNIROUTE_MEMORY_LIMIT` | `3g` | Podman memory limit |
| `OMNIROUTE_IDLE_SECONDS` | `120` | Idle grace period before auto-stop |
| `OMNIROUTE_ACTIVE_PORTS` | `20128,20131,20132` | Ports whose connections count as "dashboard in use" |

Change the idle window for the timer:

```sh
systemctl --user edit omniroute-idle.service
# [Service]
# Environment=OMNIROUTE_IDLE_SECONDS=300
systemctl --user daemon-reload
```

Debug idle detection:

```sh
OMNIROUTE_IDLE_DEBUG=1 omniroute-idle-check
```

## Security notes

- The container binds with `--network=host` and `OMNIROUTE_HOSTNAME=127.0.0.1`, so it listens on **localhost only** (not your LAN).
- OmniRoute ships with API-key auth disabled by default; after creating a key in the dashboard, set `REQUIRE_API_KEY=true` (container env / OmniRoute settings) for anything beyond local-only use.
- The Podman volume (`omniroute-data` by default) holds OmniRoute state/credentials — treat it like a password store. `uninstall.sh` keeps it unless you pass `--purge`.

## Troubleshooting

**`podman pull` fails with `403` from Docker Hub**  
Some networks block Docker Hub blob downloads. The default image uses the Google mirror (`mirror.gcr.io/cheaperinference/omniroute:3.8.55`), which is the same image. To use Docker Hub directly, set `OMNIROUTE_IMAGE=docker.io/cheaperinference/omniroute:3.8.55`.

**Dashboard says the connection isn't recognized as local / asks for a bootstrap token**  
This happens when OmniRoute binds `0.0.0.0` and sees a forwarded/non-loopback client. This setup prevents it by setting `OMNIROUTE_HOSTNAME=127.0.0.1` (the value the image actually reads). If you see it on a fresh install, grab the one-time token with:

```sh
podman logs omniroute 2>&1 | grep -i 'bootstrap token'
```

Then reload the dashboard at <http://127.0.0.1:20128/dashboard>.

**OmniRoute never auto-stops**  
An open dashboard tab keeps it alive. Close it, then wait ~2 minutes. Confirm the timer is running:

```sh
systemctl --user list-timers omniroute-idle.timer
OMNIROUTE_IDLE_DEBUG=1 omniroute-idle-check
```

**"Not supported for directory data root" / container won't start**  
Use a real Podman named volume (the default). Bind mounts from some filesystems can fail with the image's permission model.

## Uninstall

```sh
./uninstall.sh          # remove helpers/timer; keep container + data
./uninstall.sh --purge  # also remove container and data volume
```

## License

[MIT](LICENSE)
