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
  # .tar.gz, not .tar.xz: the Altare build box has no xz.
  F=$(curl -fsSL --retry 5 https://nodejs.org/dist/latest-v24.x/SHASUMS256.txt | grep -o "node-v24[^ ]*-linux-$A.tar.gz" | head -1)
  [ -n "$F" ] || { log "could not find the Node.js 24 download"; exit 1; }
  curl -fsSL --retry 5 "https://nodejs.org/dist/latest-v24.x/$F" -o "$P/tmp/node.tar.gz"
  rm -rf "$P/node" && mkdir -p "$P/node"
  tar -xzf "$P/tmp/node.tar.gz" -C "$P/node" --strip-components=1 || { log "could not unpack Node.js"; exit 1; }
  rm -f "$P/tmp/node.tar.gz"
  "$P/node/bin/node" -v >/dev/null || { log "Node.js does not run"; exit 1; }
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
  [ -x "$P/node/bin/paperclipai" ] || { log "paperclipai command missing after install"; exit 1; }
  npm cache clean --force >/dev/null 2>&1 || true
fi
# Run only the setup scripts Paperclip needs (embedded Postgres links its libraries here).
# Altare runs the install with npm_config_ignore_scripts=true, so turn scripts back on for this.
# A marker makes it run once per version, also for installs made before this step existed.
if [ ! -f "$P/.scripts-$VER" ]; then
  for pkg in esbuild protobufjs opencode-ai "@embedded-postgres/linux-$A" @paperclipai/server; do
    (cd "$PK" && npm_config_ignore_scripts=false npm rebuild "$pkg" --ignore-scripts=false --foreground-scripts --loglevel=error >/dev/null 2>&1) \
      || log "warning: setup script for $pkg failed"
  done
  touch "$P/.scripts-$VER"
fi
# OpenCode comes with Paperclip but is not on PATH after a global install. Paperclip's
# OpenCode agents run `opencode`, and OpenCode brings NVIDIA NIM, Groq, Gemini, OpenRouter,
# DeepSeek, Mistral and more: each shows up once its API key variable is set.
OC="$PK/node_modules/opencode-ai/bin/opencode.exe"
if [ -x "$OC" ]; then ln -sf "$OC" "$P/node/bin/opencode"; else log "warning: OpenCode missing"; fi
rm -rf "$P/tmp"/* 2>/dev/null || true
log "ready: Paperclip $(paperclipai --version 2>/dev/null || echo '?'), Node $(node -v), OpenCode $(opencode --version 2>/dev/null || echo missing)"
