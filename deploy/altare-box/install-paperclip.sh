#!/usr/bin/env bash
# Paperclip next to Hermes in the same Altare app. Runs during the install step, as the
# box user, without root: Node 24 and Paperclip go into /home/container/.paperclip-altare.
# Skipped when PAPERCLIP_ENABLED=0. A second run with the same version is a no-op.
set -euo pipefail
H="$(cd "$(dirname "$0")/../.." && pwd)"
P="$H/.paperclip-altare"
VER="${PAPERCLIP_VERSION:-2026.1221.0}"
log() { echo "[paperclip-altare] $*"; }
if [ "${PAPERCLIP_ENABLED:-1}" = 0 ]; then log "PAPERCLIP_ENABLED=0, skipping"; exit 0; fi

mkdir -p "$P/tmp" "$P/npm-cache" "$H/paperclip-data"
export TMPDIR="$P/tmp" npm_config_cache="$P/npm-cache"

case "$(uname -m)" in x86_64) A=x64;; aarch64|arm64) A=arm64;; *) log "unsupported CPU $(uname -m)"; exit 1;; esac
if ! "$P/node/bin/node" -v 2>/dev/null | grep -q '^v24'; then
  log "downloading Node.js 24"
  F=$(curl -fsSL --retry 5 https://nodejs.org/dist/latest-v24.x/SHASUMS256.txt | grep -o "node-v24[^ ]*-linux-$A.tar.xz" | head -1)
  curl -fsSL --retry 5 "https://nodejs.org/dist/latest-v24.x/$F" -o "$P/tmp/node.tar.xz"
  rm -rf "$P/node" && mkdir -p "$P/node"
  tar -xJf "$P/tmp/node.tar.xz" -C "$P/node" --strip-components=1 && rm -f "$P/tmp/node.tar.xz"
fi
export PATH="$P/node/bin:$PATH"

PK="$P/node/lib/node_modules/paperclipai"
if [ "$(node -p "try{require('$PK/package.json').version}catch(e){''}" 2>/dev/null)" != "$VER" ]; then
  log "installing paperclipai@$VER (about 1 GB, a few minutes)"
  # No compiler in the box: install without scripts, then run only the scripts Paperclip needs.
  # cpu-features and ssh2's native speed-up need a C compiler; ssh2 works without them.
  npm i -g "paperclipai@$VER" --ignore-scripts --no-fund --no-audit --loglevel=error
  # Some npm versions leave empty package folders; repair them.
  if [ -n "$(find "$PK/node_modules" -mindepth 1 -maxdepth 2 -type d -empty -print -quit)" ]; then
    find "$PK/node_modules" -mindepth 1 -maxdepth 2 -type d -empty -delete
    (cd "$PK" && npm install --omit=dev --ignore-scripts --no-fund --no-audit --no-save --loglevel=error)
  fi
  for pkg in esbuild protobufjs opencode-ai "@embedded-postgres/linux-$A" @paperclipai/server; do
    (cd "$PK" && npm rebuild "$pkg" --foreground-scripts --loglevel=error >/dev/null 2>&1) \
      || log "warning: setup script for $pkg failed"
  done
  [ -x "$P/node/bin/paperclipai" ] || { log "paperclipai command missing after install"; exit 1; }
  npm cache clean --force >/dev/null 2>&1 || true
fi
rm -rf "$P/tmp"/* 2>/dev/null || true
log "ready: Paperclip $(paperclipai --version 2>/dev/null || echo '?'), Node $(node -v)"
