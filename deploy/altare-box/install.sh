#!/usr/bin/env bash
# Runs during Altare's install step, as the box user, from the app folder (/home/container).
set -euo pipefail
H="$(cd "$(dirname "$0")/../.." && pwd)"
R="$H/.hermes-altare"
IMAGE="${HERMES_ALTARE_IMAGE:-ghcr.io/jangidpranshu1989-create/hermes-altare:v1.1.1}"
PROOT_URL="https://proot.gitlab.io/proot/bin/proot"
log() { echo "[hermes-altare] $*"; }
mkdir -p "$R/bin"

# Hermes is off by default now (the app runs only Paperclip). HERMES_ENABLED=1 brings it back.
if [ "${HERMES_ENABLED:-0}" = 1 ]; then
  mkdir -p "$R/tmp" "$H/hermes-data"
  if [ ! -x "$R/bin/proot" ]; then
    log "downloading proot"
    curl -fsSL --retry 5 -o "$R/bin/proot.new" "$PROOT_URL"
    chmod +x "$R/bin/proot.new" && mv "$R/bin/proot.new" "$R/bin/proot"
  fi

  PY="$(command -v python3 || command -v python)"
  log "fetching $IMAGE"
  "$PY" "$H/deploy/altare-box/fetch_rootfs.py" "$IMAGE" "$R/rootfs"

  # The box runs everything as uid/gid of this user; give it a name inside the image.
  U="$(id -u)"; G="$(id -g)"
  grep -q "^[^:]*:[^:]*:$U:" "$R/rootfs/etc/passwd" || echo "altare:x:$U:$G:altare:/opt/data/home:/bin/bash" >> "$R/rootfs/etc/passwd"
  grep -q "^[^:]*:[^:]*:$G:" "$R/rootfs/etc/group" || echo "altare:x:$G:" >> "$R/rootfs/etc/group"
else
  log "HERMES_ENABLED is not 1: skipping Hermes, the app runs only Paperclip"
  # Free the disk the old Hermes image used (about 4 GB). hermes-data is kept.
  rm -rf "$R/rootfs" "$R/tmp" "$R/guest-tmp" 2>/dev/null || true
fi

# Altare's start command is `hermes ...`, run with the app's .venv/bin first on PATH:
# put the launcher there.
V="$H/.venv/bin"; mkdir -p "$V"
install -m 0755 "$H/deploy/altare-box/launch.sh" "$V/hermes"
# Paperclip (see README). With Hermes on, a failed Paperclip install never blocks Hermes.
if [ "${HERMES_ENABLED:-0}" = 1 ]; then
  bash "$H/deploy/altare-box/install-paperclip.sh" || log "Paperclip install failed; Hermes still starts"
else
  bash "$H/deploy/altare-box/install-paperclip.sh"
fi
log "ready; start command 'hermes gateway' now runs deploy/altare-box/launch.sh"
