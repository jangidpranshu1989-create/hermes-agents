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
# Some ISPs reset connections to *.app.github.dev, so also publish the Webapp
# through a Cloudflare quick tunnel and use that as the public URL.
docker rm -f hermes-tunnel >/dev/null 2>&1 || true
docker run -d --name hermes-tunnel --restart unless-stopped --network host \
  cloudflare/cloudflared:latest tunnel --no-autoupdate --url http://127.0.0.1:9120 >/dev/null
for i in $(seq 1 60); do
  CF_URL=$(docker logs hermes-tunnel 2>&1 | grep -oE 'https://[a-z0-9-]+\.trycloudflare\.com' | head -1)
  [ -n "$CF_URL" ] && break; sleep 2
done
if [ -n "${CF_URL:-}" ]; then PUBLIC_URL="$CF_URL"; echo "$CF_URL" > "$HOME/hermes-url.txt"; fi

run() {
  docker rm -f hermes >/dev/null 2>&1 || true
  docker run -d --name hermes --restart unless-stopped --network host \
    -v "$DATA:/opt/data" \
    -e HERMES_UID="$(id -u)" -e HERMES_GID="$(id -g)" \
    -e HERMES_DASHBOARD_BASIC_AUTH_USERNAME="$HERMES_USER" \
    -e HERMES_DASHBOARD_BASIC_AUTH_PASSWORD="$HERMES_PASSWORD" \
    -e HERMES_DASHBOARD_BASIC_AUTH_SECRET="$HERMES_SECRET" \
    ${GROQ_API_KEY:+-e GROQ_API_KEY="$GROQ_API_KEY"} \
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
# Groq (OpenAI-compatible) as the default model provider when a key is present.
h config set providers.groq.api https://api.groq.com/openai/v1
h config set providers.groq.key_env GROQ_API_KEY
if [ -n "${GROQ_API_KEY:-}" ]; then
  h config set model.provider custom:groq
  h config set model.default "${GROQ_MODEL:-openai/gpt-oss-120b}"
fi
docker restart hermes
echo "Hermes Webapp: $PUBLIC_URL"
# Phone browsers and the Hermes Mobile app cannot pass GitHub's private-port
# sign-in, so publish the port; Hermes' own sign-in still protects it.
gh codespace ports visibility 9120:public -c "$CODESPACE_NAME" >/dev/null 2>&1 || true

sleep 60; report done-1
sleep 240; report done-2
