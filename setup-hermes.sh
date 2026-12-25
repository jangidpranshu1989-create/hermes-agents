#!/usr/bin/env bash
# Altare App Hosting install step for this branch (altare-run).
# Altare's install command calls `bash ./setup-hermes.sh ...`; instead of a native install
# (which needs make/system libraries the Altare box lacks), this sets up the official
# Hermes image under proot. See deploy/altare-box/README.md.
exec bash "$(cd "$(dirname "$0")" && pwd)/deploy/altare-box/install.sh"
