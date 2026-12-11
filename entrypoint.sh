#!/bin/bash
# entrypoint.sh - FlexServ (its gateway and its Transformers backend) behind the
# session's token gate, in a private network of its own.
#
#   node's network (shared)                     FlexServ's private network (web/osp-netns.py)
#   gate  $OSP_APP_BIND:$OSP_APP_PORT -> app.sock -> forward -> 127.0.0.1:8000 gateway
#                                                                 -> 127.0.0.1:8001 backend
#   proxy egress.sock <------------------------------ relay 127.0.0.1:3128 <- HTTP(S)_PROXY
#         -> the internet (model downloads, LLM providers), never the node itself
#
# Why it looks like this (osp-ops plan section 3.9):
#   * FlexServ's gateway listens on every interface and cannot use a Unix
#     socket, and its backend is a second TCP server. In a private network
#     (plan D-14, the kit's web/private-net.sh) neither is on the node's
#     network; the gate reaches the gateway through app.sock.
#   * FlexServ's own token cannot be turned off. Each session gets a new one,
#     which FlexServ receives through its environment and the gate sends on
#     every request it lets through (OSP_APP_UPSTREAM_TOKEN_FILE): users and
#     programs only ever use the session token.
#   * Programs may send the session token as "Authorization: Bearer <token>"
#     (OSP_APP_BEARER=1), browsers as ?token= and then a cookie. The token
#     exchange also leaves the session token where FlexServ's page looks for
#     its token (OSP_APP_TOKEN_STORAGE_KEY), so its curl examples carry it.
#
# Several processes, so this script stays and supervises them
# (web/supervise.sh): bash, not sh.
#
# Settings (environment; README, "Settings"):
#   FlexServ's own: BACKEND_DEFAULT_MODEL, BACKEND_DEVICE, BACKEND_DTYPE, ...
#     (flexserv-gateway --help), passed through unchanged; arguments after
#     the image name reach flexserv-gateway too.
#   PUB_MODEL_REPO   the public model pool (default /app/models/public): a
#                    system's shared models, bound read-only.
#   PRI_MODEL_REPO   the private pool (default /app/models/private): the
#                    user's own models, and where fetched models go. When it
#                    is not a writable folder (nothing bound there), a folder
#                    in the job directory is used instead, for this job only.
#   OSP_PRIVATE_NET  auto (default), 1 or 0: the kit's (web/private-net.sh).
set -eu
umask 077

# Bulk scratch directory. The scheduler may hand us a TMPDIR the container
# cannot see; under the OSP run profile the app definition sets
# TMPDIR=<job directory>/tmp. Take the first candidate that can actually be
# written, and say so when it is not TMPDIR.
_pick_tmpdir() {
    for _d in "${TMPDIR:-}" /tmp "${HOME:-}"; do
        [ -n "$_d" ] || continue
        mkdir -p "$_d" 2>/dev/null || continue
        [ -w "$_d" ] || continue
        printf '%s' "$_d"
        return 0
    done
    return 1
}
_tmpdir_was="${TMPDIR:-}"
TMPDIR="$(_pick_tmpdir)" || {
    echo "[app] no writable scratch directory (tried TMPDIR, /tmp, HOME)" >&2
    exit 1
}
export TMPDIR
if [ -n "$_tmpdir_was" ] && [ "$_tmpdir_was" != "$TMPDIR" ]; then
    echo "[app] TMPDIR=$_tmpdir_was is not writable in this container; using $TMPDIR" >&2
fi

. /app/web/session-env.sh
. /app/web/supervise.sh
. /app/web/private-net.sh

# What the gate's /healthz asks FlexServ for: 200 once the gateway answers and
# its backend is up. Needs no token (the gate sends FlexServ's anyway).
export OSP_APP_HEALTH_PATH="${OSP_APP_HEALTH_PATH:-healthz/ready}"
# Programs may use the session token as a bearer token.
export OSP_APP_BEARER=1
# FlexServ's page keeps its token in the browser's local storage under this
# key and builds its curl examples from it. The gate's token exchange puts the
# session token there, so the examples work as shown, for programs too; the
# gate replaces the header on the page's own requests anyway. The cost: the
# session token is readable by scripts on the session's pages.
export OSP_APP_TOKEN_STORAGE_KEY=flexserv_smoke_token

# --------------------------------------------------------------------------
# FlexServ's secrets: new for each session, in the session directory (0600),
# never printed and never on a command line. FlexServ gets them through its
# environment (--secret-env below); the gate sends the token. The admin
# secret is set so that the gateway does not make one and print it into the
# job's output; nothing in a session uses it.
# --------------------------------------------------------------------------
unset FLEXSERV_TOKEN FLEXSERV_ADMIN_SECRET
OSP_APP_UPSTREAM_TOKEN_FILE="$(osp_secret_file flexserv-token)"
export OSP_APP_UPSTREAM_TOKEN_FILE
_admin_file="$(osp_secret_file flexserv-admin-secret)"

# A folder per session under $TMPDIR (the job directory under the profile),
# named like the session directory: room for large files, nothing secret.
_session_bulk="$TMPDIR/${OSP_APP_SOCK_DIR##*/}"

# --------------------------------------------------------------------------
# The model pools
# --------------------------------------------------------------------------
: "${PUB_MODEL_REPO:=/app/models/public}"
: "${PRI_MODEL_REPO:=/app/models/private}"
if [ -z "$(ls -A "$PUB_MODEL_REPO" 2>/dev/null)" ]; then
    echo "[app] the public model pool ($PUB_MODEL_REPO) is empty: no shared models are bound on this system" >&2
fi
if ! { [ -d "$PRI_MODEL_REPO" ] && [ -w "$PRI_MODEL_REPO" ]; }; then
    _pri_was="$PRI_MODEL_REPO"
    PRI_MODEL_REPO="$_session_bulk/models"
    mkdir -p "$PRI_MODEL_REPO"
    echo "[app] no private model pool at $_pri_was (nothing writable bound there): models fetched in this" >&2
    echo "[app] session go to $PRI_MODEL_REPO, in the job directory, and are not kept for the next one" >&2
fi
# Hugging Face's cache beside the private pool's models, so a fetched model's
# download is kept where the model is.
case "${HF_HOME:-}" in ""|/tmp|/tmp/*) HF_HOME="$PRI_MODEL_REPO/.hf_cache" ;; esac
mkdir -p "$HF_HOME" 2>/dev/null || {
    echo "[app] cannot create HF_HOME=$HF_HOME; using $_session_bulk/hf_cache" >&2
    HF_HOME="$_session_bulk/hf_cache"; mkdir -p "$HF_HOME"
}
export PUB_MODEL_REPO PRI_MODEL_REPO HF_HOME

# --------------------------------------------------------------------------
# Where FlexServ writes
# --------------------------------------------------------------------------
# Compile caches can grow large: in the job directory, not the small private
# /tmp. A value the job set itself is kept, unless it points into /tmp.
for _v in TORCHINDUCTOR_CACHE_DIR TRITON_CACHE_DIR; do
    case "${!_v:-}" in
        ""|/tmp|/tmp/*) _n=${_v%_CACHE_DIR}; printf -v "$_v" '%s' "$_session_bulk/cache/${_n,,}" ;;
    esac
    mkdir -p "${!_v}"
    export "${_v?}"
done
# The gateway's small state (lock files, runtime configuration, the state of
# model fetches) in the session directory; its log files, which grow with
# every request, beside the caches. They hold request paths and timings,
# never a token: the session token never reaches FlexServ, and its own
# arrives as a header, which the gateway does not log.
_state="$OSP_APP_SOCK_DIR/flexserv"
_logs="$_session_bulk/logs"
mkdir -p "$_state/config" "$_state/fetch" "$_logs"
export GATEWAY_STARTUP_LOCK_FILE="$_state/start.lock" \
       GATEWAY_READINESS_LOCK_FILE="$_state/ready.lock" \
       GATEWAY_RUNTIME_CONFIG_DIR="$_state/config" \
       GATEWAY_MODEL_FETCH_STATE_DIR="$_state/fetch" \
       GATEWAY_LOG_FILE="$_logs/gateway.log" \
       GATEWAY_TRACE_LOG_FILE="$_logs/gateway-trace.log"
# When FlexServ fetches a model, it passes some of the client's headers on to
# the source. Not Authorization: the gate replaces it with FlexServ's own
# token, which must not leave the session. A Hugging Face token for gated
# models still goes as X-HF-Token (FlexServ's page has a box for it).
export GATEWAY_MODEL_FETCH_HEADER_PASSTHROUGH=x-hf-token,x-tapis-token
# Plain log lines in the job's output, without terminal color codes.
export NO_COLOR=1

# --------------------------------------------------------------------------
# The services
# --------------------------------------------------------------------------
# FlexServ, registered first so that it is stopped last, after the gate. In
# its private network (or, with OSP_PRIVATE_NET=0 or under Docker, on the
# container's network): the gateway on 8000, managing its backend on 8001 on
# loopback; a forwarder from app.sock to 8000; outbound through the session's
# proxy. Started without OSP_APP_TOKEN.
osp_spawn_private flexserv --forward 8000 \
    --secret-env FLEXSERV_TOKEN="$OSP_APP_UPSTREAM_TOKEN_FILE" \
    --secret-env FLEXSERV_ADMIN_SECRET="$_admin_file" -- \
    /app/flexserv/bin/flexserv-gateway \
        --manage-backend \
        --backend-kind transformers \
        --backend-server /app/flexserv/backend/backend_server.py \
        --port 8000 \
        --backend-port 8001 \
        --backend-host 127.0.0.1 \
        "$@"

# The gate, once the forwarder's socket exists. The forwarder makes it at
# once; the gate's /healthz says 503 until FlexServ answers behind it.
_i=0
until [ -S "$OSP_APP_SOCK_DIR/app.sock" ]; do
    _i=$((_i + 1))
    [ "$_i" -lt 300 ] || { echo "[app] FlexServ's socket did not appear" >&2; exit 1; }
    sleep 0.1
done
osp_spawn critical gate nginx -- /app/web/token-gate.sh

osp_supervise
