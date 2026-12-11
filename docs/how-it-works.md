# How app-web-flexserv works

The design, for people who maintain the image or build on it. How OSP runs it
is in [osp-portal.md](osp-portal.md); the rules every OSP app follows are in
[app-template's `CONVENTIONS.md`](https://github.com/OneSciencePlace/app-template/blob/main/CONVENTIONS.md),
and the shared session files in its `web/README.md`.

## The shape

```
node's network (shared)                      FlexServ's private network
  gate  $OSP_APP_BIND:$OSP_APP_PORT ─▶ app.sock ─▶ forward ─▶ 127.0.0.1:8000  flexserv-gateway
                                                                  └─▶ 127.0.0.1:8001  backend (Transformers)
  proxy egress.sock ◀──────────────────────────── relay 127.0.0.1:3128 ◀── HTTP(S)_PROXY
    └─▶ the internet: model downloads, LLM providers (never loopback, link-local, multicast or the node itself)
```

Every OSP interactive app has one shape: the app on a Unix socket in the
session's private directory (`$OSP_APP_SOCK_DIR`), the token gate in front as
the session's only TCP listener. FlexServ cannot take that shape on its own:

- **Its gateway listens on every interface** (`0.0.0.0:<port>`), with no
  option for an address or a Unix socket, and its backend is a second TCP
  server. So FlexServ runs in a private network the image makes itself (osp-ops
  plan D-14; the kit's `web/private-net.sh` and `web/osp-netns.py`): an
  unprivileged user, network and mount namespace with only a loopback. A
  forwarder inside it (`web/osp-egress.py forward`) listens on
  `$OSP_APP_SOCK_DIR/app.sock`, which the gate reaches across the namespace,
  and passes every connection to the gateway's port.
- **It has its own token, which cannot be turned off** (it says
  "Authentication: enabled" even with no token set). So each session gets a
  new FlexServ token, made with the kit's `osp_secret_file` in the session
  directory. FlexServ receives it through its environment (`FLEXSERV_TOKEN`,
  never a command line); the gate sends it as `Authorization: Bearer <it>` on
  every request it lets through (`OSP_APP_UPSTREAM_TOKEN_FILE`), replacing
  whatever the client sent. Users and programs only ever use the session
  token, and FlexServ never sees that.
- **Programs as well as browsers.** `OSP_APP_BEARER=1` lets a request in that
  carries the session token as `Authorization: Bearer <token>`, with no cookie
  and no redirect; browsers use `?token=` once and then a cookie, as in every
  OSP app.
- **FlexServ's page builds its curl examples from the token it keeps in the
  browser's local storage** (`flexserv_smoke_token`). With
  `OSP_APP_TOKEN_STORAGE_KEY`, the gate's token exchange (the link the user
  follows) also puts the session token there, so the page's token box is
  filled and its examples are right for programs, with nothing changed in
  FlexServ. The page's own requests carry it too, and the gate replaces it
  with FlexServ's token on the way in. The cost: the session token is
  readable by scripts on the session's pages, where the cookie alone is
  `HttpOnly`, and stays in the browser's storage after the session (useless
  by then).
- **Its admin secret** is set the same way (`FLEXSERV_ADMIN_SECRET`, new each
  session). Without it the gateway makes one and prints it twice in its
  start-up log, which is the job's output. Nothing in a session uses it.

## The session's processes

| Name in the log | What | Where |
|---|---|---|
| `flexserv` | `web/osp-netns.py run`, the parent of the forwarder, the relay and `flexserv-gateway`, which starts the backend itself (`--manage-backend`) | the private network |
| `egress` | `web/osp-egress.py proxy`, the outbound proxy, on a Unix socket in the session directory | the node's network |
| `gate` | nginx, the token gate | the node's network |

The supervisor (`web/supervise.sh`) watches the three: if any of them ends,
the session ends (`1`); a cancel ends it with `143`. Inside, `osp-netns.py`
watches its own children the same way: the forwarder, the relay or FlexServ
ending ends it, and with it the session.

## Where files go

| What | Where | Why |
|---|---|---|
| FlexServ's token and admin secret, the gate's configuration, the sockets | `$OSP_APP_SOCK_DIR` (`0700`, the session's private `/tmp`) | secrets and sockets |
| the gateway's lock files, runtime configuration, model-fetch state | `$OSP_APP_SOCK_DIR/flexserv/` | small, per session |
| the gateway's log files | `$TMPDIR/<session dir>/logs/` (the job directory) | they grow with every request; no token in them |
| compile caches (`TORCHINDUCTOR_CACHE_DIR`, `TRITON_CACHE_DIR`) | `$TMPDIR/<session dir>/cache/` | large |
| models: the private pool | `/app/models/private`, bound from the user's folder; else `$TMPDIR/<session dir>/models/` for this job | the user's own |
| models: the public pool | `/app/models/public`, bound read-only | a system's shared models |
| Hugging Face's cache | `$PRI_MODEL_REPO/.hf_cache` | beside the models it downloaded |

When FlexServ fetches a model it passes some of the client's headers to the
source. `GATEWAY_MODEL_FETCH_HEADER_PASSTHROUGH` drops `Authorization` from
that list (keeping `X-HF-Token` and `X-Tapis-Token`), so FlexServ's own token,
which the gate puts there, never leaves the session.

## Variables

Set by the caller (the app definition, `docker run -e`, `apptainer run --env`):

| Variable | Default | Meaning |
|---|---|---|
| `OSP_APP_PORT` | `8080` | the gate's port; ≥ 1024 |
| `OSP_APP_TOKEN` | generated | the session token; never on a command line |
| `OSP_APP_BIND` | `127.0.0.1` | the gate's address; `0.0.0.0` only for a local `docker run -p` or inside a Docker job's own network |
| `OSP_APP_TOKEN_NAME` | `token` | the URL parameter the token arrives in |
| `OSP_PRIVATE_NET` | `auto` | `auto`, `1` or `0`: whether FlexServ gets its private network ([osp-portal.md](osp-portal.md#the-private-network)) |
| `PUB_MODEL_REPO`, `PRI_MODEL_REPO` | `/app/models/public`, `/app/models/private` | the model pools inside the container |
| `HF_HOME` | `$PRI_MODEL_REPO/.hf_cache` | Hugging Face's cache |
| `BACKEND_*`, `GATEWAY_*` | FlexServ's | FlexServ's own settings (`flexserv-gateway --help`), passed through; arguments after the image name reach `flexserv-gateway` too |

Set by the image (in `entrypoint.sh`; a caller's value is replaced):
`OSP_APP_BEARER=1`, `OSP_APP_TOKEN_STORAGE_KEY=flexserv_smoke_token`,
`OSP_APP_UPSTREAM_TOKEN_FILE`, `FLEXSERV_TOKEN`,
`FLEXSERV_ADMIN_SECRET`, `GATEWAY_MODEL_FETCH_HEADER_PASSTHROUGH`, the
gateway's file paths above, `NO_COLOR=1`, and FlexServ's ports (`--port 8000`,
`--backend-port 8001`, `--backend-host 127.0.0.1`), which are only ever on
the private network.

## Design notes

- **The base image is FlexServ's author's**, pinned by digest, with what OSP
  needs added on top (nginx, the kit, the entrypoint) rather than rebuilt from
  FlexServ's sources. A FlexServ release is a new `FROM` line
  ([osp-staff.md](osp-staff.md#keeping-up-with-flexserv)).
- **No models are built in.** FlexServ's models are large and many; they come
  from the pools, bound on each system, or are fetched by the user. An app
  with a fixed model can build it in ([build-your-own.md](build-your-own.md)).
- **FlexServ's own Python runs the kit's scripts** (`OSP_PYTHON`), so the
  image needs no second Python.
- **Readiness** is FlexServ's `/healthz/ready`, which answers `200` once its
  backend is up; it needs no token. `/v1/flexserv/health` needs FlexServ's
  token at the gateway.
- **No log-out.** FlexServ's page has no way to end the session; it runs until
  the job is canceled or its time is up.
