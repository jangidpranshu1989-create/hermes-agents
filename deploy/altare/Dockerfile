# Hermes Agent for Altare Docker Apps (always on, fixed https://<name>.go.altare.global).
# Pinned to a release so a broken "latest" never takes the server down.
# To upgrade: change HERMES_VERSION, let the image workflow publish, then
# `altr docker set hermes --tag <new tag>`.
ARG HERMES_VERSION=v1.1.1
FROM nousresearch/hermes-agent:${HERMES_VERSION}

USER root
COPY --chmod=0755 altare-start.sh /opt/altare/altare-start.sh

ENV HERMES_HOME=/opt/data \
    PYTHONDONTWRITEBYTECODE=1 \
    S6_KILL_GRACETIME=15000

EXPOSE 9120
# Altare keeps /opt/data (set as the app's "Data folder") across restarts and redeploys.
ENTRYPOINT ["/opt/altare/altare-start.sh"]
# The gateway runs under s6 supervision: if it crashes, s6 restarts it in ~1 s.
CMD ["gateway", "run"]
