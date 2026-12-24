#!/usr/bin/env bash
# Starts Hermes Agent (official Docker image) inside this Codespace and
# serves the Webapp on port 9120 behind a username/password sign-in.
set -u
exec >> /tmp/hermes-start.log 2>&1
# Report non-secret health info to the codespace-status branch so the
# deployment can be checked without opening the Codespace.
report() {
  dir=$(mktemp -d)
  {
    echo "stage: ${1:-}"
    echo "time: $(date -u +%FT%TZ)"
    echo "url: ${PUBLIC_URL:-}"
    echo "container: $(docker ps -a --filter name=hermes --format '{{.Status}}')"
    echo "webapp_http_local: $(curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1:9120/ || true)"
    echo "--- start log ---"; tail -n 40 /tmp/hermes-start.log 2>/dev/null
    echo "--- container log ---"; docker logs --tail 60 hermes 2>&1
    echo "--- webapp status ---"; docker exec hermes hermes webapp --status 2>&1 | tail -n 20
  } | grep -viE 'password|secret|token=|api_key|apikey|sk-' > "$dir/status.txt"
  ( cd "$dir" && git init -q && git checkout -q -b codespace-status && git add status.txt && \
    git -c user.name=hermes-codespace -c user.email=hermes@codespace.local commit -qm status && \
    git push -qf "https://github.com/${GITHUB_REPOSITORY:-jangidpranshu1989-create/hermes-agents}.git" codespace-status ) || true
  rm -rf "$dir"
}
DATA="$HOME/.hermes"
PASSFILE="$HOME/.hermes-login"
IMAGE="${HERMES_IMAGE:-nousresearch/hermes-agent:latest}"
mkdir -p "$DATA"

report booting
for i in $(seq 1 60); do docker info >/dev/null 2>&1 && break; sleep 2; done

if [ -n "${HERMES_PASSWORD:-}" ]; then
  umask 077
  printf 'HERMES_USER=admin\nHERMES_PASSWORD=%s\nHERMES_SECRET=%s\n' "$HERMES_PASSWORD" "${HERMES_SECRET:-$(openssl rand -base64 32)}" > "$PASSFILE"
fi
if [ ! -f "$PASSFILE" ]; then
  umask 077
  printf 'HERMES_USER=admin\nHERMES_PASSWORD=%s\nHERMES_SECRET=%s\n' \
    "$(openssl rand -base64 18 | tr -d '/+=' | cut -c1-16)" "$(openssl rand -base64 32)" > "$PASSFILE"
fi
. "$PASSFILE"

PUBLIC_URL="https://${CODESPACE_NAME}-9120.${GITHUB_CODESPACES_PORT_FORWARDING_DOMAIN:-app.github.dev}"

run() {
  docker rm -f hermes >/dev/null 2>&1 || true
  docker run -d --name hermes --restart unless-stopped --network host \
    -v "$DATA:/opt/data" \
    -e HERMES_UID="$(id -u)" -e HERMES_GID="$(id -g)" \
    -e HERMES_DASHBOARD_BASIC_AUTH_USERNAME="$HERMES_USER" \
    -e HERMES_DASHBOARD_BASIC_AUTH_PASSWORD="$HERMES_PASSWORD" \
    -e HERMES_DASHBOARD_BASIC_AUTH_SECRET="$HERMES_SECRET" \
    "$IMAGE" gateway run
}

docker pull "$IMAGE"
report pulled
run
# Wait for first-boot seeding, then point the Webapp at the Codespace URL.
for i in $(seq 1 60); do [ -f "$DATA/config.yaml" ] && break; sleep 2; done
sleep 5
h() { docker exec hermes hermes "$@"; }
h config set webapp.enabled true
h config set webapp.host 127.0.0.1
h config set webapp.port 9120
h config set webapp.public_url "$PUBLIC_URL"
docker restart hermes
echo "Hermes Webapp: $PUBLIC_URL"

sleep 60; report done-1
sleep 240; report done-2
