#!/usr/bin/env bash
# Altare start command target (installed as .venv/bin/hermes). Runs the official Hermes image
# under proot with the Webapp on $PORT, and restarts Hermes whenever it stops.
H=/home/container; [ -d "$H/.hermes-altare" ] || H="$(cd "$(dirname "$0")/../.." && pwd)"
R="$H/.hermes-altare"; DATA="$H/hermes-data"
PORT="${PORT:-${SERVER_PORT:-9120}}"
log() { echo "[hermes-altare] $(date -u +%H:%M:%S) $*"; }
mkdir -p "$DATA/home" "$R/tmp" "$R/guest-tmp"

trim() { local s="$1"; s="${s#"${s%%[![:space:]]*}"}"; printf '%s' "${s%"${s##*[![:space:]]}"}"; }
USER_NAME="$(trim "${HERMES_USER:-${HERMES_USERNAME:-admin}}")"
PASS="$(trim "${HERMES_PASSWORD:-}")"
if [ -z "$PASS" ]; then log "ERROR: set HERMES_PASSWORD in the app's variables"; sleep 30; exit 1; fi
# A fixed sign-in secret, kept in the data folder, so browser sessions survive restarts.
[ -s "$DATA/.dashboard-secret" ] || head -c 32 /dev/urandom | od -An -tx1 | tr -d ' \n' > "$DATA/.dashboard-secret"
SECRET="${HERMES_SECRET:-$(cat "$DATA/.dashboard-secret")}"

guest() {
  PROOT_TMP_DIR="$R/tmp" "$R/bin/proot" -r "$R/rootfs" \
    -b /proc -b /dev -b /sys -b /etc/resolv.conf -b /etc/hosts \
    -b "$DATA:/opt/data" -b "$R/guest-tmp:/tmp" -w /opt/data \
    /usr/bin/env -u VIRTUAL_ENV -u PYTHONHOME -u PYTHONPATH -u LD_LIBRARY_PATH \
      HOME=/opt/data/home HERMES_HOME=/opt/data USER=altare TMPDIR=/tmp \
      PATH=/opt/hermes/bin:/opt/hermes/.venv/bin:/opt/data/.local/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
      PLAYWRIGHT_BROWSERS_PATH=/opt/hermes/tools HERMES_RUNTIME_DIR=/opt/hermes/tools \
      PYTHONDONTWRITEBYTECODE=1 HERMES_GATEWAY_NO_SUPERVISE=1 \
      HERMES_DASHBOARD_BASIC_AUTH_USERNAME="$USER_NAME" \
      HERMES_DASHBOARD_BASIC_AUTH_PASSWORD="$PASS" \
      HERMES_DASHBOARD_BASIC_AUTH_SECRET="$SECRET" \
      "$@"
}
cfg() { guest /opt/hermes/.venv/bin/hermes config set "$@" >/dev/null 2>&1 || log "config set $1 failed"; }

[ -f "$DATA/config.yaml" ] || cp "$R/rootfs/opt/hermes/cli-config.yaml.example" "$DATA/config.yaml"
cfg webapp.enabled true
# The Webapp's own sign-in (stored in the data folder), from HERMES_USERNAME / HERMES_PASSWORD.
printf '%s\n' "$PASS" | guest /opt/hermes/.venv/bin/hermes webapp password --username "$USER_NAME" --password-stdin >/dev/null 2>&1 \
  && log "Webapp sign-in set for user $USER_NAME" || log "setting the Webapp password failed"
cfg webapp.host 0.0.0.0
cfg webapp.port "$PORT"
[ -n "${ALTARE_URL:-}" ] && cfg webapp.public_url "$ALTARE_URL"
if [ -n "${GROQ_API_KEY:-}" ]; then
  cfg providers.groq.api https://api.groq.com/openai/v1
  cfg providers.groq.key_env GROQ_API_KEY
  cfg model.provider custom:groq
  cfg model.default "${GROQ_MODEL:-openai/gpt-oss-120b}"
fi
[ -n "${HERMES_MODEL_PROVIDER:-}" ] && cfg model.provider "$HERMES_MODEL_PROVIDER"
[ -n "${HERMES_MODEL:-}" ] && cfg model.default "$HERMES_MODEL"

CHILD=
trap 'log "stopping"; [ -n "$CHILD" ] && kill -TERM "$CHILD" 2>/dev/null; wait "$CHILD" 2>/dev/null; exit 0' TERM INT
delay=2
while :; do
  rm -f "$DATA"/gateway.pid "$DATA"/gateway.lock "$DATA"/gateway.sock
  log "starting Hermes (Webapp on port $PORT, ${ALTARE_URL:-no public URL})"
  started=$(date +%s)
  guest /opt/hermes/.venv/bin/hermes gateway run --no-supervise &
  CHILD=$!
  wait "$CHILD"; rc=$?; CHILD=
  [ $(( $(date +%s) - started )) -gt 300 ] && delay=2
  log "Hermes stopped (exit $rc); restarting in ${delay}s"
  sleep "$delay"; delay=$(( delay < 60 ? delay * 2 : 60 ))
done
