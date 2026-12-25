# Hermes Agent on Altare App Hosting (free, always on, fixed URL)

The Altare app "Hermes agents" deploys this repo's `main` branch. Its install
command runs `setup-hermes.sh`, which here calls `deploy/altare-box/install.sh`:

1. downloads proot and unpacks the official Hermes image
   (`ghcr.io/jangidpranshu1989-create/hermes-altare:v1.1.1`, built from
   `nousresearch/hermes-agent:v1.1.1`) into `/home/container/.hermes-altare/rootfs`
   (skipped when the image hasn't changed);
2. installs `launch.sh` as `.venv/bin/hermes`, so the app's start command
   `hermes gateway` runs Hermes under proot.

`launch.sh` sets the Webapp to `0.0.0.0:$PORT` with `public_url=$ALTARE_URL`
(https://hermes-agents.go.altare.global), signs in with `HERMES_USERNAME` /
`HERMES_PASSWORD` from the app's variables, uses Groq when `GROQ_API_KEY` is set,
and restarts Hermes whenever it stops. Data lives in `/home/container/hermes-data`
(mounted as `/opt/data`) and survives restarts and deploys.

Upgrade Hermes: publish a new tag of the image, change `HERMES_ALTARE_IMAGE`
default in install.sh (or set it as an app variable) and redeploy.
