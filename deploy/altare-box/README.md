# Paperclip on Altare App Hosting (free, always on, fixed URL)

**Now: the app runs only Paperclip** at `https://hermes-agents.go.altare.global` (the app's own
address, no extra domain needed). Hermes is off by default; set the app variable
`HERMES_ENABLED=1` to bring it back (the old two-app setup described below).

Paperclip-only install skips the Hermes image (and deletes `.hermes-altare/rootfs` to free about
4 GB); `hermes-data` is kept. First start: find `PAPERCLIP FIRST ADMIN LINK` in the console log,
open it once and create your account. Paperclip-only needs no `HERMES_PASSWORD`.

---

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

## Paperclip in the same app

The same free app also runs [Paperclip](https://github.com/paperclipai/paperclip) (one-person
company dashboard). `install-paperclip.sh` puts Node 24 and `paperclipai` in
`/home/container/.paperclip-altare` (no root needed). At start, `launch.sh` runs three things and
restarts any of them if it stops:

| Part | Listens on | Reached at |
|--|--|--|
| `router.js` | the app's port (`$PORT`) | both names below |
| Hermes Webapp | `127.0.0.1:9121` | `https://hermes-agents.go.altare.global` (unchanged) |
| Paperclip | `127.0.0.1:3100` | `https://paperclip-hermes-agents.go.altare.global` |

The router picks the app by the name the request came in on, so one port serves both.

One-time setup in the Altare console:

1. App -> **Network -> Domains** -> add name `paperclip-hermes-agents`, type **HTTPS**, on the
   app's port. (Another name works too: set it as the variable `PAPERCLIP_DOMAIN`.)
2. Redeploy. The first install downloads about 1 GB more and takes a few minutes.
3. Open the console log and find `PAPERCLIP FIRST ADMIN LINK`. Open that link once and create
   your account; you become the owner. The link is also saved in
   `paperclip-data/first-admin-invite.txt` and is valid for 7 days.

Paperclip runs in login mode (`authenticated`), and only answers on its own name. People who sign
up without an invite get no access to anything. Data (embedded Postgres, files, secrets key) lives
in `/home/container/paperclip-data` and survives restarts and redeploys.

Variables (all optional): `PAPERCLIP_ENABLED=0` turns Paperclip off (Hermes goes back to the
app's port directly), `PAPERCLIP_DOMAIN`, `PAPERCLIP_VERSION` (default `2026.1221.0`),
`PAPERCLIP_NODE_MB` (Node memory cap, default 1536), `PAPERCLIP_AUTH_DISABLE_SIGN_UP=true` to stop
new sign-ups after you have joined. Model keys like `GROQ_API_KEY`, `OPENAI_API_KEY` or
`ANTHROPIC_API_KEY` are visible to Paperclip's agents as well. `hermes <command>` (anything but
`gateway`) runs the Hermes CLI, so Paperclip's Hermes adapter can use the same Hermes.
