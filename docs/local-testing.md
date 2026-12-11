# Building and testing app-web-flexserv on your own computer

How to build the image from this repository and run it the way OSP does. For
what the pieces do, see [how-it-works.md](how-it-works.md); for how OSP runs
it, see [osp-portal.md](osp-portal.md).

You need Docker on an Intel or AMD (amd64) machine with room for a large image
(FlexServ's base image is about 5 GB compressed), and Apptainer for the second
half (Linux only). An NVIDIA GPU is optional.

## Build

```bash
bash -n entrypoint.sh                  # a syntax check, before anything else
docker build -t app-web-flexserv:dev .
```

The build pulls the kit image named on the first `FROM` line of the
`Dockerfile` (`ghcr.io/onescienceplace/app-kit`, the shared session files) and
FlexServ's image on the second. Its last step, the kit's `check-deps.sh`,
prints `WARNING` lines for anything the session files need that the image
lacks; there should be none.

## Run with Docker

```bash
export OSP_APP_TOKEN=$(openssl rand -hex 32)
mkdir -p ~/flexserv-models
docker run --rm --user "$(id -u):$(id -g)" \
  -p 127.0.0.1:8080:8080 -e OSP_APP_BIND=0.0.0.0 -e OSP_APP_TOKEN \
  -v ~/flexserv-models:/app/models/private \
  app-web-flexserv:dev
```

Open `http://localhost:8080/?token=$OSP_APP_TOKEN` (print it with
`echo $OSP_APP_TOKEN`). `-e OSP_APP_TOKEN` with no `=value` copies the token
from your environment, so it is not on the command line. Add `--gpus all`
before the image name for an NVIDIA GPU.

From a program, with the same token:

```bash
curl -H "Authorization: Bearer $OSP_APP_TOKEN" http://localhost:8080/v1/models
```

**Under Docker FlexServ runs without its private network.** Docker's default
security profile refuses the namespaces the private network needs, so the
image starts FlexServ on the container's own network and says so
(`[private-net] no private network here …`). That is expected: each container
has a network of its own, and FlexServ's ports are not published. To try the
private network, use Apptainer (below).

### Why `--user`

Docker starts a container as root unless told otherwise; Apptainer never
does. `--user "$(id -u):$(id -g)"` runs it as you, which matches how OSP runs
it, and makes the models it fetches into `~/flexserv-models` yours. Your uid
has no entry in the image's `/etc/passwd`, so a line saying
`whoami will fail (harmless)` may appear; it is harmless. Running with
`--user "$(id -u):0"` instead lets the entrypoint add an entry.

## Run with Apptainer, as OSP does

Make a `.sif` from the image you built, then run it under OSP's interactive run
profile, from a job directory of its own:

```bash
docker save app-web-flexserv:dev -o app-web-flexserv.tar
apptainer build app-web-flexserv.sif docker-archive://app-web-flexserv.tar

mkdir -p job/tmp ~/flexserv-models && cd job
export APPTAINERENV_OSP_APP_TOKEN=$(openssl rand -hex 32)
unset APPTAINER_BIND APPTAINER_BINDPATH SINGULARITY_BIND SINGULARITY_BINDPATH
apptainer run \
  --contain --pid --ipc --cleanenv --no-mount bind-paths,cwd \
  --pwd "$PWD" --bind "$PWD:$PWD" \
  --bind "$HOME/flexserv-models:/app/models/private" \
  --env OSP_APP_PORT=8080 --env TMPDIR="$PWD/tmp" \
  ../app-web-flexserv.sif
```

Add `--nv` for an NVIDIA GPU. SingularityCE reads `SINGULARITYENV_OSP_APP_TOKEN`
instead; set both if unsure. In another terminal on the same machine:

```bash
curl -s http://127.0.0.1:8080/healthz; echo        # ok, once FlexServ is ready
ss -ltn                                            # only 127.0.0.1:8080 of this session
```

FlexServ's own ports (8000, 8001) must not appear in `ss -ltn`: they are in the
session's private network. The log's first lines say whether the private
network was made (`[flexserv] [netns] private network: …`). If it says
`cannot make a private network on this system`, the machine does not allow
unprivileged user and network namespaces: check `sysctl user.max_user_namespaces
user.max_net_namespaces` (both above 0) and, on Ubuntu 24.04 and later,
`sysctl kernel.apparmor_restrict_unprivileged_userns`. The log line names the
settings it read.

From another machine, forward the port first: `ssh -L 8080:127.0.0.1:8080 <host>`.

## Check that it ended properly

Press Ctrl+C (or `kill -TERM` the `apptainer` process). It should end with
status `143`, the log's last line `[supervise] session ended`, and nothing of
the session left running:

```bash
ps -u "$USER" -o pid,args | grep -E 'flexserv|osp-|nginx' | grep -v grep || echo "nothing left"
```

## Known problems

- **Apple Silicon:** the image is linux/amd64 only. It builds and runs under
  emulation (`--platform linux/amd64`) very slowly, and the session supervisor's
  start-up check may fail there (it checks each program by its name in
  `/proc/<pid>/comm`); use an amd64 machine.
- **Disk space:** the image, its `.tar` and its `.sif` together need well over
  20 GB.
- **The first request for a model is slow:** FlexServ loads (and, if needed,
  fetches) it then.
