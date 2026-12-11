# The shared session files (web/: the session contract, the token gate, the
# supervisor, the private network) come from app-template's kit image rather
# than a copy kept in this repo: a fix to them reaches this image by bumping
# this line. A branch build of the kit until app-kit 1.3.0 is released.
FROM ghcr.io/onescienceplace/app-kit:sha-c6d63ab@sha256:8f43154b7a6624d341311a36f2db8a48c399c872dde34166b136b4c34a3f6493 AS kit

# FlexServ 1.4.6, from its author's image: FlexServ's gateway
# (/app/flexserv/bin/flexserv-gateway, a web page and an OpenAI-style API)
# and its Transformers backend (/app/flexserv/backend/), on Ubuntu 24.04 with
# CUDA and PyTorch in a Python 3.14 environment (/app/venvs/flexserv). Pinned
# by its index digest; this image is built for linux/amd64.
FROM zhangwei217245/flexserv-transformers:1.4.6@sha256:351c46d014177369cd5bb821e5c07572dc3e388eb1d0e3b4e9f434869a1c940d

# The base image ends as its own user; the build steps below need root.
USER root
ENV DEBIAN_FRONTEND=noninteractive

# nginx-light and gettext-base (envsubst) are the token gate's; bash is the
# entrypoint's shell (web/supervise.sh needs bash >= 5.1). Ubuntu 24.04's
# nginx-light has the auth_request module the gate's /healthz needs.
RUN apt-get update && apt-get install -y --no-install-recommends \
        nginx-light gettext-base bash \
    && rm -rf /var/lib/apt/lists/*

# A .sif is read-only and Apptainer runs as the invoking user, so every path
# FlexServ and its libraries write to has to be somewhere writable. These are
# the image's fallbacks, in /tmp; entrypoint.sh moves the large ones (compile
# caches, the gateway's logs) under $TMPDIR, the job directory, per session.
#
# OSP_PYTHON: the Python that runs the kit's private-network scripts
# (web/osp-netns.py, web/osp-egress.py). FlexServ's own has the full standard
# library they need, so the image needs no second Python.
#
# The model pools are FlexServ's own settings: a public pool (a system's
# shared models, bound read-only) and a private one (the user's own, where
# FlexServ also puts the models it fetches). Both are mount points made below.
ENV HOME=/tmp \
    XDG_CACHE_HOME=/tmp/.cache \
    MPLCONFIGDIR=/tmp/matplotlib \
    OSP_PYTHON=/app/venvs/flexserv/bin/python \
    FLEXSERV_VENV=/app/venvs/flexserv \
    FLEXSERV_BACKEND_TYPE=transformers \
    PUB_MODEL_REPO=/app/models/public \
    PRI_MODEL_REPO=/app/models/private \
    BACKEND_TRUST_REMOTE_CODE=false \
    BACKEND_CONTINUOUS_BATCHING=false

# The gate owns OSP_APP_PORT and checks the session token; FlexServ listens on
# its own port inside the session's private network, never on the node's.
# OSP_APP_TOKEN_NAME is deliberately NOT an ENV here: BuildKit's
# SecretsUsedInArgOrEnv check matches on the word TOKEN and warns, and
# web/session-env.sh already defaults it to `token`. The gate binds
# $OSP_APP_BIND, 127.0.0.1 by default; a local `docker run -p` needs
# -e OSP_APP_BIND=0.0.0.0.
ENV OSP_APP_PORT=8080
EXPOSE 8080

# Readiness is the gate's /healthz (OSP_APP_HEALTH_PATH, in entrypoint.sh),
# not a Docker health check of FlexServ's port, which is not on the
# container's network when FlexServ runs in its private network.
HEALTHCHECK NONE

# /etc/passwd group-writable so the entrypoint can add an entry for the
# runtime uid when run as `--user "$(id -u):0"`. Harmless otherwise, and
# read-only under Apptainer, which supplies the entry itself. Safe only
# because the image has no setuid programs (the end of this file).
RUN chmod g=u /etc/passwd /etc/group

COPY --from=kit /app/web/ /app/web/
COPY entrypoint.sh /app/entrypoint.sh
# Explicit modes. COPY preserves the build context's permissions, so a checkout
# made under a restrictive umask yields 0600/0700 files that the runtime user --
# `docker run --user`, or any user at all under Apptainer -- cannot even read.
# (The kit's files arrive with their modes set.)
RUN chmod 0755 /app/entrypoint.sh

# The model pools' mount points: binds land on them (a system's public pool,
# read-only; a user's own private pool), and without a bind the entrypoint
# uses a folder in the job directory instead.
RUN mkdir -p /app/models/public /app/models/private \
    && chmod 0755 /app/models/public /app/models/private

# The working directory: Docker gets it from WORKDIR, Apptainer from wherever
# the job runs. /data is a mount point, writable by whoever runs the
# container, so a run without a bind mount still works for a non-root user.
RUN mkdir -p /data && chmod 1777 /data

# No setuid or setgid programs (the base image has 12: su, mount, passwd...).
# With /etc/passwd group-writable, a setuid su under a plain `docker run`
# would be a way to root. A default, not a rule (osp-ops plan D-13), but
# setuid files fail the image's validation. Keep it after the last package
# install.
RUN find / -xdev -perm /6000 -type f -exec chmod a-s {} + || true

# Warnings, never a failed build: anything the kit's files need that the image
# lacks (nginx with auth_request, envsubst, bash, Python for the private
# network).
RUN /app/web/check-deps.sh session gate supervisor private-net

WORKDIR /data
USER flexserv

ENTRYPOINT ["/app/entrypoint.sh"]
# Arguments after the image name (Tapis appArgs) reach flexserv-gateway; the
# base image's command, if any, does not.
CMD []
