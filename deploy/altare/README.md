# Hermes Agent on Altare (free, always on, fixed URL)

Image: `ghcr.io/jangidpranshu1989-create/hermes-altare:v1.1.1`
(built, tested and published by https://github.com/jangidpranshu1989-create/hermes-altare)

Altare console -> Create app -> Docker image:

| Setting | Value |
|---|---|
| Image | `ghcr.io/jangidpranshu1989-create/hermes-altare:v1.1.1` |
| Port | `9120` |
| Data folder | `/opt/data` |
| Start command | leave empty |
| Variables | `HERMES_PASSWORD`, `HERMES_SECRET` (long random), `GROQ_API_KEY` |

The URL `https://<name>.go.altare.global` never changes. The data folder
is kept across restarts and redeploys. Hermes is supervised inside the
container and is restarted within seconds if it crashes.
Sign in as `admin` (or `HERMES_USER`) with `HERMES_PASSWORD`.
