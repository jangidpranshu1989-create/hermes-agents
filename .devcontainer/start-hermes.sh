#!/usr/bin/env bash
# Starts Hermes Agent (official Docker image) inside this Codespace and
# serves the Webapp on port 9120 behind a username/password sign-in.
set -u
DATA="$HOME/.hermes"
PASSFILE="$HOME/.hermes-login"
IMAGE="${HERMES_IMAGE:-nousresearch/hermes-agent:latest}"
mkdir -p "$DATA"

for i in $(seq 1 60); do docker info >/dev/null 2>&1 && break; sleep 2; done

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
