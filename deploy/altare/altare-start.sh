#!/usr/bin/env bash
# Boot script for Hermes Agent on Altare.
#  1. points the Webapp at the app's port and its fixed public URL ($ALTARE_URL)
#  2. sets up the sign-in and the model provider from the app's variables
#  3. hands over to the image's normal entrypoint (s6 supervises and restarts Hermes)
set -u
DATA="${HERMES_HOME:-/opt/data}"
HERMES_BIN=/opt/hermes/.venv/bin/hermes
PORT="${PORT:-9120}"
PUBLIC_URL="${PUBLIC_URL:-${ALTARE_URL:-}}"
log() { echo "[altare-start] $*"; }

mkdir -p "$DATA"
if [ -z "${HERMES_PASSWORD:-}" ] || [ -z "${HERMES_SECRET:-}" ]; then
  log "ERROR: set HERMES_PASSWORD and HERMES_SECRET in the app's variables; the public Webapp needs a sign-in."
  exit 1
fi
export HERMES_DASHBOARD_BASIC_AUTH_USERNAME="${HERMES_USER:-admin}"
export HERMES_DASHBOARD_BASIC_AUTH_PASSWORD="$HERMES_PASSWORD"
# A fixed secret keeps browser sign-ins valid across restarts.
export HERMES_DASHBOARD_BASIC_AUTH_SECRET="$HERMES_SECRET"

# Seed config.yaml on first boot so it can be edited before Hermes starts.
[ -f "$DATA/config.yaml" ] || cp /opt/hermes/cli-config.yaml.example "$DATA/config.yaml"
# Everything in the data folder belongs to the "hermes" user, and config edits
# run as that user so they never leave root-owned files behind.
chown -R hermes:hermes "$DATA" 2>/dev/null || true
h() {
  /command/s6-setuidgid hermes env HOME="$DATA/home" HERMES_HOME="$DATA" \
    "$HERMES_BIN" config set "$@" >/dev/null 2>&1 || log "config set $1 failed"
}
h webapp.enabled true
h webapp.host 0.0.0.0
h webapp.port "$PORT"
[ -n "$PUBLIC_URL" ] && h webapp.public_url "$PUBLIC_URL"

# Groq (OpenAI-compatible) as the model provider when a key is present,
# same as the earlier Codespaces setup.
if [ -n "${GROQ_API_KEY:-}" ]; then
  h providers.groq.api https://api.groq.com/openai/v1
  h providers.groq.key_env GROQ_API_KEY
  h model.provider custom:groq
  h model.default "${GROQ_MODEL:-openai/gpt-oss-120b}"
fi
# Optional overrides for any other provider Hermes supports.
[ -n "${HERMES_MODEL_PROVIDER:-}" ] && h model.provider "$HERMES_MODEL_PROVIDER"
[ -n "${HERMES_MODEL:-}" ] && h model.default "$HERMES_MODEL"

# A stale lock or socket from a hard stop must not block the next start.
rm -f "$DATA"/gateway.pid "$DATA"/gateway.lock "$DATA"/gateway.sock
chown -R hermes:hermes "$DATA" 2>/dev/null || true

log "Hermes Webapp: ${PUBLIC_URL:-http://0.0.0.0:$PORT}"
exec /opt/hermes/docker/entrypoint-dispatch.sh "$@"
