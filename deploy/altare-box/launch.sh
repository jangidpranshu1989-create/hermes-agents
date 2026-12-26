#!/usr/bin/env bash
# Altare start command target (installed as .venv/bin/hermes). Runs the official Hermes image
# under proot with the Webapp on $PORT, and restarts Hermes whenever it stops.
H=/home/container; [ -d "$H/.hermes-altare" ] || H="$(cd "$(dirname "$0")/../.." && pwd)"
R="$H/.hermes-altare"; DATA="$H/hermes-data"
PORT="${PORT:-${SERVER_PORT:-9120}}"
# Paperclip (installed by install-paperclip.sh) shares the app: a small router takes the public
# port and sends the Paperclip name to Paperclip and every other name to Hermes.
P="$H/.paperclip-altare"; PC_DATA="$H/paperclip-data"
PUBLIC_PORT="$PORT"; HERMES_HOST=0.0.0.0; WITH_PC=0
# Hermes is off by default: the app runs only Paperclip. HERMES_ENABLED=1 runs Hermes too.
HERMES_ON="${HERMES_ENABLED:-0}"
log() { echo "[hermes-altare] $(date -u +%H:%M:%S) $*"; }
if [ "${PAPERCLIP_ENABLED:-1}" != 0 ] && [ -x "$P/node/bin/node" ] && [ -x "$P/node/bin/paperclipai" ]; then
  WITH_PC=1; HERMES_HOST=127.0.0.1; PORT="${HERMES_INTERNAL_PORT:-9121}"
fi
if [ "$HERMES_ON" != 1 ] && [ "$WITH_PC" != 1 ]; then
  log "ERROR: Hermes is off and Paperclip is not installed. Redeploy so the install step runs, or set HERMES_ENABLED=1."
  sleep 30; exit 1
fi
[ "$HERMES_ON" = 1 ] && mkdir -p "$DATA/home" "$R/tmp" "$R/guest-tmp"

trim() { local s="$1"; s="${s#"${s%%[![:space:]]*}"}"; printf '%s' "${s%"${s##*[![:space:]]}"}"; }
USER_NAME="$(trim "${HERMES_USER:-${HERMES_USERNAME:-admin}}")"
PASS="$(trim "${HERMES_PASSWORD:-}")"
if [ "$HERMES_ON" = 1 ]; then
  if [ -z "$PASS" ]; then log "ERROR: set HERMES_PASSWORD in the app's variables"; sleep 30; exit 1; fi
  # A fixed sign-in secret, kept in the data folder, so browser sessions survive restarts.
  [ -s "$DATA/.dashboard-secret" ] || head -c 32 /dev/urandom | od -An -tx1 | tr -d ' \n' > "$DATA/.dashboard-secret"
  SECRET="${HERMES_SECRET:-$(cat "$DATA/.dashboard-secret")}"
fi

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
# Anything other than the gateway start runs the Hermes CLI in the image, e.g. `hermes chat -q hi`.
case "${1:-gateway}" in gateway) ;; *) exec_cli=1 ;; esac
if [ "${exec_cli:-0}" = 1 ] && [ "$HERMES_ON" != 1 ]; then echo "Hermes is off in this app (set HERMES_ENABLED=1 to use it)." >&2; exit 1; fi
if [ "${exec_cli:-0}" = 1 ]; then guest /opt/hermes/.venv/bin/hermes "$@"; exit $?; fi
cfg() { guest /opt/hermes/.venv/bin/hermes config set "$@" >/dev/null 2>&1 || log "config set $1 failed"; }

if [ "$HERMES_ON" = 1 ]; then
  [ -f "$DATA/config.yaml" ] || cp "$R/rootfs/opt/hermes/cli-config.yaml.example" "$DATA/config.yaml"
  cfg webapp.enabled true
  # The Webapp's own sign-in (stored in the data folder), from HERMES_USERNAME / HERMES_PASSWORD.
  printf '%s\n' "$PASS" | guest /opt/hermes/.venv/bin/hermes webapp password --username "$USER_NAME" --password-stdin >/dev/null 2>&1 \
    && log "Webapp sign-in set for user $USER_NAME" || log "setting the Webapp password failed"
  cfg webapp.host "$HERMES_HOST"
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
fi

# Keeps one background service running: restarts it with a growing pause if it stops.
keep() {
  local name="$1"; shift; local d=2 t0
  while :; do
    t0=$(date +%s); log "starting $name"
    "$@"; log "$name stopped (exit $?); restarting in ${d}s"
    [ $(( $(date +%s) - t0 )) -gt 300 ] && d=2
    sleep "$d"; d=$(( d < 60 ? d * 2 : 60 ))
  done
}
SIDE=()
if [ "$WITH_PC" = 1 ]; then
  A_HOST="${ALTARE_URL:-https://hermes-agents.go.altare.global}"; A_HOST="${A_HOST#*://}"; A_HOST="${A_HOST%%/*}"
  # Paperclip only: it takes the app's own name. With Hermes on, it gets its own paperclip-* name.
  if [ "$HERMES_ON" = 1 ]; then PC_DEFAULT="paperclip-${A_HOST}"; else PC_DEFAULT="$A_HOST"; fi
  PC_DOMAIN="${PAPERCLIP_DOMAIN:-$PC_DEFAULT}"; PC_DOMAIN="${PC_DOMAIN#*://}"; PC_DOMAIN="${PC_DOMAIN%%/*}"
  PC_URL="https://$PC_DOMAIN"
  mkdir -p "$PC_DATA" "$P/tmp"
  # Common other names for the provider keys OpenCode reads.
  [ -z "${NVIDIA_API_KEY:-}" ] && [ -n "${NVIDIA_NIM_API_KEY:-${NIM_API_KEY:-}}" ] && export NVIDIA_API_KEY="${NVIDIA_NIM_API_KEY:-$NIM_API_KEY}"
  [ -z "${GEMINI_API_KEY:-}" ] && [ -n "${GOOGLE_API_KEY:-}" ] && export GEMINI_API_KEY="$GOOGLE_API_KEY"
  pc_providers() { local k o=""; for k in NVIDIA_API_KEY GROQ_API_KEY GEMINI_API_KEY GOOGLE_GENERATIVE_AI_API_KEY OPENROUTER_API_KEY DEEPSEEK_API_KEY MISTRAL_API_KEY CEREBRAS_API_KEY TOGETHER_API_KEY XAI_API_KEY OPENAI_API_KEY ANTHROPIC_API_KEY; do [ -n "${!k:-}" ] && o="$o ${k%_API_KEY}"; done; echo "${o:- none}"; }
  pc_env() {
    env PATH="$P/node/bin:$PATH" HOME="$PC_DATA/home" TMPDIR="$P/tmp" PAPERCLIP_HOME="$PC_DATA" \
      NODE_OPTIONS="--max-old-space-size=${PAPERCLIP_NODE_MB:-1536}" \
      HOST=127.0.0.1 PORT="${PAPERCLIP_INTERNAL_PORT:-3100}" \
      PAPERCLIP_DEPLOYMENT_MODE=authenticated PAPERCLIP_DEPLOYMENT_EXPOSURE=private \
      PAPERCLIP_PUBLIC_URL="$PC_URL" PAPERCLIP_AUTH_BASE_URL_MODE=explicit \
      PAPERCLIP_AUTH_PUBLIC_BASE_URL="$PC_URL" PAPERCLIP_ALLOWED_HOSTNAMES="$PC_DOMAIN" \
      PAPERCLIP_TELEMETRY_DISABLED=1 "$@"
  }
  mkdir -p "$PC_DATA/home"
  # First boot has no config: onboard writes it (login mode) and starts the server; later boots just run.
  # A Paperclip crash can leave its embedded PostgreSQL running, and the next start then refuses
  # to reuse it. Stop the leftover database first (fast shutdown keeps data safe).
  pc_db_stop() {
    local f="$PC_DATA/instances/default/db/postmaster.pid" pid l
    # alive = running and not a zombie (the box's PID 1 may never reap a dead postgres)
    alive() { [ -n "$1" ] && [ -r "/proc/$1/stat" ] && ! awk '{exit ($3=="Z"||$3=="X")?0:1}' "/proc/$1/stat" 2>/dev/null; }
    if [ -f "$f" ]; then
      pid=$(head -1 "$f" 2>/dev/null | tr -dc 0-9)
      if alive "$pid"; then
        log "stopping leftover Paperclip database (pid $pid)"
        kill -INT "$pid" 2>/dev/null
        for _ in $(seq 1 30); do alive "$pid" || break; sleep 1; done
        alive "$pid" && kill -KILL "$pid" 2>/dev/null && sleep 1
      fi
      alive "$pid" || rm -f "$f"
    fi
    # Socket lock files left in /tmp by a database that is gone block the next start.
    for l in /tmp/.s.PGSQL.*.lock; do
      [ -f "$l" ] || continue
      pid=$(head -1 "$l" 2>/dev/null | tr -dc 0-9)
      alive "$pid" || { rm -f "$l" "${l%.lock}"; log "removed stale database socket lock $l"; }
    done
    return 0
  }
  pc_start() {
    pc_db_stop
    if [ -f "$PC_DATA/instances/default/config.json" ]; then
      pc_env "$P/node/bin/paperclipai" run -d "$PC_DATA"
    else
      pc_env "$P/node/bin/paperclipai" onboard --yes --no-install-service --bind lan -d "$PC_DATA"
    fi
  }
  ( cd "$PC_DATA" && keep Paperclip pc_start ) &
  SIDE+=($!)
  ( keep router env PATH="$P/node/bin:$PATH" ROUTER_PORT="$PUBLIC_PORT" HERMES_INTERNAL_PORT="$PORT" \
      PAPERCLIP_INTERNAL_PORT="${PAPERCLIP_INTERNAL_PORT:-3100}" PAPERCLIP_DOMAIN="$PC_DOMAIN" \
      ROUTE_ALL_TO_PAPERCLIP="$([ "$HERMES_ON" = 1 ] && echo 0 || echo 1)" \
      "$P/node/bin/node" "$H/deploy/altare-box/router.js" ) &
  SIDE+=($!)
  # First boot: no admin yet, so print a one-time sign-up link for you (shown in the app's console).
  ( for _ in $(seq 1 120); do
      curl -fs "http://127.0.0.1:${PAPERCLIP_INTERNAL_PORT:-3100}/api/health" >/dev/null 2>&1 && break; sleep 5
    done
    out=$(pc_env "$P/node/bin/paperclipai" auth bootstrap-ceo -d "$PC_DATA" --base-url "$PC_URL" --expires-hours 168 2>&1)
    link=$(printf '%s' "$out" | grep -o "$PC_URL/invite/[A-Za-z0-9_]*" | head -1)
    if [ -n "$link" ]; then
      printf '%s\n' "$link" > "$PC_DATA/first-admin-invite.txt"
      log "PAPERCLIP FIRST ADMIN LINK (open once, create your account): $link"
    elif printf '%s' "$out" | grep -qi "already"; then
      log "Paperclip admin already set up: $PC_URL"
    else
      log "Paperclip admin link not created; bootstrap said: $(printf '%s' "$out" | tail -5 | tr '\n' ' ')"
    fi ) &
  SIDE+=($!)
  if [ "$HERMES_ON" = 1 ]; then log "Paperclip: $PC_URL  (add this name in the app's Network -> Domains as HTTPS)"
  else log "Paperclip: $PC_URL  (Hermes is off; Paperclip uses the app's own address)"; fi
  log "AI keys found for:$(pc_providers)  (set e.g. NVIDIA_API_KEY, GROQ_API_KEY, GEMINI_API_KEY in Settings -> Variables)"
fi

# If proot dies hard, the Hermes it ran can be left behind (parent = PID 1) still holding the
# Webapp port, so the next Hermes can't serve. Stop such leftovers before each start.
stop_stale_hermes() {
  local d p ppid
  for d in /proc/[0-9]*; do
    p=${d#/proc/}
    [ "$p" = $$ ] && continue
    tr '\0' ' ' < "$d/cmdline" 2>/dev/null | grep -q "gateway run --no-supervise" || continue
    ppid=$(awk '{print $4}' "$d/stat" 2>/dev/null)
    [ "$ppid" = 1 ] || continue
    log "stopping leftover Hermes (pid $p)"; kill -KILL "$p" 2>/dev/null
  done
  return 0
}
CHILD=
trap 'log "stopping"; for p in "${SIDE[@]}"; do pkill -TERM -P "$p" 2>/dev/null; kill -TERM "$p" 2>/dev/null; done; pkill -f "paperclipai run" 2>/dev/null; [ -n "$CHILD" ] && kill -TERM "$CHILD" 2>/dev/null; wait "$CHILD" 2>/dev/null; exit 0' TERM INT
if [ "$HERMES_ON" != 1 ]; then
  # Only Paperclip: the background loops above keep it and the router running.
  while :; do wait; sleep 1; done
fi
delay=2
while :; do
  stop_stale_hermes
  rm -f "$DATA"/gateway.pid "$DATA"/gateway.lock "$DATA"/gateway.sock
  log "starting Hermes (Webapp on $HERMES_HOST:$PORT, ${ALTARE_URL:-no public URL})"
  started=$(date +%s)
  guest /opt/hermes/.venv/bin/hermes gateway run --no-supervise &
  CHILD=$!
  wait "$CHILD"; rc=$?; CHILD=
  [ $(( $(date +%s) - started )) -gt 300 ] && delay=2
  log "Hermes stopped (exit $rc); restarting in ${delay}s"
  sleep "$delay"; delay=$(( delay < 60 ? delay * 2 : 60 ))
done
