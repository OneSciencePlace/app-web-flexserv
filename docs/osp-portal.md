# How OSP runs app-web-flexserv

For people who write the Tapis app definition, maintain the launcher, or
release the image. To build and try the image yourself, see
[local-testing.md](local-testing.md); for the design, see
[how-it-works.md](how-it-works.md).

## The path from the portal to FlexServ

```
browser or program ──https──▶ Satellite proxy ──reverse SSH tunnel──▶ 127.0.0.1:OSP_APP_PORT on the node
                                                                      (the gate, inside the container)
                                                                         │ $OSP_APP_SOCK_DIR/app.sock
                                                                         ▼
                                                      FlexServ, in the session's private network
```

1. A user starts the app on an OSP site. The portal submits a Tapis job for
   the app's definition, which names the image (`<version>@sha256:<digest>`),
   the system and the run options.
2. On the node, the launcher (`tapis_osp_scripts`) starts the container with
   the session's token in its environment and opens a reverse SSH tunnel from
   the node's `127.0.0.1:OSP_APP_PORT` to a Satellite proxy. It should hand
   out the link only once the gate's `/healthz` answers `200`
   ([below](#readiness-and-the-end-of-a-session)).
3. The user gets
   `https://<session-label>.<sat-id>.sat.<domain>/?token=<token>`. The Satellite
   proxy holds the TLS certificate; the gate checks the token, swaps it for a
   cookie, and passes the browser through to FlexServ. It also leaves the
   token where FlexServ's page looks for its own, so the page's curl examples
   carry it. A program sends the same token as `Authorization: Bearer <token>`
   on every request instead.

FlexServ never sees the session token. Its own token, which cannot be turned
off, is new for each session and known only to FlexServ and the gate, which
sends it on every request it lets through.

## The run profile

The flags go, unchanged, into the Tapis app definition (the owning module's
`tapis/apps/`, or `site-<osp-site>/tapis/apps/` for an app of one OSP site).
They are never built into the image. `${JobWorkingDir}` is Tapis's macro for the
job directory.

In the portal's app form, the flags go in **Parameters** -> **Container launch
arguments**, with `${PWD}` for the job directory (the launcher starts the
container there), and every environment variable goes in **Parameters** ->
**Environment variables**, as `NAME=value`, never as `--env` in the launch
arguments ([osp-app-setup.md](osp-app-setup.md)).

**Apptainer / Singularity**, interactive:

```
--contain --pid --ipc --cleanenv --no-mount bind-paths,cwd --pwd ${JobWorkingDir} --bind ${JobWorkingDir}:${JobWorkingDir}
```

with these values passed to the container:

| Variable | How | Value |
|---|---|---|
| `OSP_APP_TOKEN` | made by the portal for each job; the app form's **Session token binding** names it `OSP_APP_TOKEN`. On the node, **environment only**: `APPTAINERENV_OSP_APP_TOKEN` and `SINGULARITYENV_OSP_APP_TOKEN` | a new token per session, at most 200 characters of `A-Z a-z 0-9 . _ ~ -` |
| `OSP_APP_PORT` | made by the portal and the launcher for each job; not set in the form | the port the tunnel connects to (≥ 1024) |
| `TMPDIR` | **Parameters** -> **Environment variables** | `${PWD}/tmp` in the form (`${JobWorkingDir}/tmp`) |
| `OSP_APP_BIND` | not passed | the image defaults to `127.0.0.1`, where the tunnel connects |

**Additions** this app may need on a system, each recorded with its reason in
that pairing's validation record (part C):

| Addition | When |
|---|---|
| `--nv` (and `CUDA_VISIBLE_DEVICES` passed on) | jobs on GPU nodes |
| `--bind <pool>:/app/models/public:ro` | the system offers a shared model pool |
| `--bind <that user's folder>:/app/models/private` | the user's own private pool ([below](#the-model-pools)) |
| `--bind /etc/resolv.conf:/etc/resolv.conf:ro` | systems where containers under the profile get no DNS server (seen on the AWS ParallelCluster); the outbound proxy resolves names on the node's side |

The token never goes on a command line: `ps` shows every command line to every
user of the node. The launcher also unsets `APPTAINER_BIND`,
`APPTAINER_BINDPATH`, `SINGULARITY_BIND` and `SINGULARITY_BINDPATH`. What each
flag closes is in
[app-template's `CONVENTIONS.md`](https://github.com/OneSciencePlace/app-template/blob/main/CONVENTIONS.md#2a-security-model-shared-accounts),
§2a. Never add a bind of a scratch parent such as `/scratch`.

**Docker** (planned; not yet used on OSP): the Docker profile in the same
section of `CONVENTIONS.md`, on a network of the job's own, with
`OSP_APP_BIND=0.0.0.0`, a fixed `OSP_APP_PORT`, the token in the job's
`--env-file`, and `--gpus` on GPU hosts. FlexServ then runs on the job's own
network (Docker refuses the private network's namespaces, and each job has a
network of its own anyway).

Adding the profile to an existing Tapis app, or changing it, makes a new app
version; so does a new image digest (osp-conventions, "Versions").

## The private network

FlexServ's gateway listens on every interface and cannot use a Unix socket,
and its backend is a second TCP server. Under Apptainer / Singularity a
session has no network namespace of its own, so on the node's network both
would be reachable by every other session and user of the node. The image
therefore makes a private network for FlexServ itself (osp-ops plan D-14,
app-template's `web/private-net.sh`): an unprivileged user, network and mount
namespace with only a loopback. The gate stays on the node's network and
reaches FlexServ through `$OSP_APP_SOCK_DIR/app.sock`; FlexServ reaches the
internet (model downloads, LLM providers) through the session's outbound
proxy, which refuses loopback, link-local addresses (the cloud metadata
service), multicast and the node's own addresses. The profile is unchanged.

- **What a system must allow:** unprivileged user and network namespaces
  (`user.max_user_namespaces` and `user.max_net_namespaces` above 0,
  `kernel.unprivileged_userns_clone` = 1 where it exists, no AppArmor or
  seccomp rule against them). Part A records it for each system that offers
  the app.
- **Where it cannot be made**, the image refuses to start under Apptainer /
  Singularity, saying why. `OSP_PRIVATE_NET=0` starts it without one (the
  user's choice, with a warning in the log); `1` insists on one everywhere;
  `auto`, the default, is right for both runtimes.
- **GPUs** are expected to work inside the namespaces (`--nv` binds the
  device files, which a network namespace does not touch, and the session's
  own uid is mapped), but this is not yet confirmed on a GPU system.

## The model pools

FlexServ keeps models in two pools inside the container:

- **Public**, `/app/models/public`: a system's shared models, bound
  read-only (an addition above). Without one the pool is empty.
- **Private**, `/app/models/private`: the user's own models, and where
  models fetched from FlexServ's page go. Bound read-write from a folder of
  that user's. Without a writable bind, the image uses a folder in the job
  directory for the session, and says so in the log; nothing is kept for the
  next session.

On a system where sessions run under a shared account, each session must bind
**only its own user's folder**, never a folder that other users' pools sit
under: the code that starts the session is the only thing that tells users
apart there, so it must pick the right folder (as for a persistent home,
app-template's `web/README.md`). A course's layout of per-user folders is in
osp-ops, `design/app-course-use/setup-details.md`.

A Hugging Face token for gated models is entered by the user in FlexServ's
page, which sends it with each fetch; it is not an app variable (Tapis writes
app variables into the job directory).

## Readiness and the end of a session

- **Ready:** `GET /healthz` on the gate is not behind the token. It answers
  `503` until FlexServ's gateway reports itself ready (the gate asks it for
  `/healthz/ready`, which waits for the backend), then `200` `ok`. It returns
  nothing from FlexServ. The launcher should hand out the link only after a
  `200`.
- **Ended:** the container's exit status says how.

  | Exit status | Meaning |
  |---|---|
  | `1` | FlexServ, the outbound proxy or the gate died |
  | `143` | the job was canceled (SIGTERM) |

  FlexServ has no way to log out: a session runs until it is canceled or its
  time runs out.
- **Closing the browser tab** ends nothing.
- **Logs:** FlexServ's, the proxy's and the gate's output reaches the job's
  stderr with a `[name] ` prefix; FlexServ's own log files are in the job
  directory, under `tmp/osp-app-<…>/logs/`. No token appears in either, unless
  the container had to make its own session token because none was passed.

## Images and versions

| Image | What it is | Pinned by |
|---|---|---|
| `ghcr.io/onescienceplace/app-web-flexserv` | the Docker (OCI) image | Docker app definitions |
| `ghcr.io/onescienceplace/app-web-flexserv-sif` | the Apptainer `.sif`, an ORAS artifact | Apptainer app definitions, validation records |

The two have different digests. App definitions pin `<version>@sha256:<digest>`,
never `latest`. The version is FlexServ's (`1.4.6`), with `-osp<n>` for a
change OSP makes without a new FlexServ (`1.4.6-osp1`); a release is a git tag
`v<version>`. A rebuild, a release included, is a new digest: it is validated
again before the portal offers it.
