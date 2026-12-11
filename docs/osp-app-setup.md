# Setting up FlexServ in an OSP portal

We'll be building an app that opens FlexServ in your browser: a server for AI
models with a web page to manage and try them, running on the cluster. The
same session also answers your own programs, through an OpenAI-style API.

This is an interactive app: it runs as a job, and while the job runs you
connect to it from the portal with a private link that works only for you.

*Creation steps, streamlined for a tutorial walk-through. The values below are
for the tutorial on Expanse; for another system, use its own system and
scheduler profile. What each value does is in [osp-portal.md](osp-portal.md).
Interactive apps are offered to other users only on systems OSP staff have
validated ([osp-staff.md](osp-staff.md)); this one also needs a system that
allows unprivileged user and network namespaces
([osp-portal.md](osp-portal.md#the-private-network)).*

## 0. Put the image on the system

Log in to the system (Expanse), pull the image into a folder under your home
directory, and make a folder for your own models:

```bash
mkdir -p $HOME/singularity/flexserv $HOME/flexserv/models
cd $HOME/singularity/flexserv
singularity pull oras://ghcr.io/onescienceplace/app-web-flexserv-sif:latest
echo $HOME          # you need this path in step 1
```

This makes `app-web-flexserv-sif_latest.sif` in that folder. The image is
large; the pull takes a while.

## 1. Create the app

Navigate to the left-hand menu -> **Create** -> **App**.

You will be taken to the "Create App" form, where you can fill in the
following values. Replace `<home>` with the path `echo $HOME` printed.

| Form name | Value |
|---|---|
| App Name | `<username> FlexServ` |
| App ID | `<username>.apps.tutorial.flexserv.web.expanse` |
| App version | `0.1.0` |
| Summary | FlexServ |
| App type | Web |
| Container runtime | Singularity |
| Singularity runtime options | Singularity run |
| Scheduler profile | Add existing -> start typing "expanse" -> select and add "Expanse scheduler profile for ospdev" |
| Container image name | `$HOME/singularity/flexserv/app-web-flexserv-sif_latest.sif` |
| Available system | Expanse ospdev |
| Default system | Expanse ospdev |
| Input type | Form |
| **Parameters** | |
| -> Environment variables | `TMPDIR=${PWD}/tmp` |
| -> Container launch arguments | `--contain --pid --ipc --cleanenv --no-mount bind-paths,cwd --pwd ${PWD} --bind ${PWD}:${PWD} --bind <home>/flexserv/models:/app/models/private` |
| **Runtime resources** | |
| -> Memory | 16000 MBs |

The container launch arguments are OSP's interactive run profile (the session
sees only its own job directory, its home and `/tmp` are private and empty,
and no other session can see its processes), plus one addition: your models
folder, as FlexServ's private pool. Copy them exactly.

- **On a GPU node**, add `--nv` to the container launch arguments, so the
  session can use the node's GPUs.
- **A shared model pool**, where the system has one, is a read-only addition:
  `--bind <the pool's folder>:/app/models/public:ro`.
- **On a system where sessions run under an account shared with other users**
  of the portal, `<home>` is that account's home, and every user of the app
  would share one "private" pool. There the pool must be a folder per portal
  user, chosen by whatever starts the session ([osp-portal.md](osp-portal.md#the-model-pools));
  leave the models bind out until that is arranged, and models fetched in a
  session are kept only for that job.

Environment variables never go in the container launch arguments as `--env`:
each one goes in the **Environment variables** box under **Parameters**, as
`NAME=value`, one per line. `TMPDIR` puts large temporary files in the job
directory. FlexServ's own settings go there too, for example
`BACKEND_DEFAULT_MODEL=Qwen/Qwen3.5-0.8B` (the README's "Settings").

You don't set a port or a token: the portal and the proxy make both for each
job, as `OSP_APP_PORT` and the session token, when it is launched. Step 2 tells
the portal what name the app expects the token under.

When all the above look OK, click **Save** at the bottom. You should get a
banner notification that the app was created and that you can now configure
the form.

## 2. Configure the app form

The app reads its session token from the environment variable `OSP_APP_TOKEN`.
Without this step the token never reaches it, and no **Connect** button
appears.

a) View the app you just saved, and click the **Configure app form** button.

b) At the top, move the selected tab name from **View** -> **Build**.

c) Edit the **Session token binding** element: set **Environment variable
name** to `OSP_APP_TOKEN`.

d) When finished, select **Save**.

## 3. Test run

At the top, move the selection from **Build** back to **View**.

Enter an Allocation ID, and choose a run time long enough for your session.

Then click **Submit**!

## 4. Connect

After submitting, the status page shows the job's progress. Possible statuses
include Staging, Processing inputs, Queued, Running, Finished, Failed.

Once the job is Running and FlexServ has started, a **Connect** button
appears. Click it. FlexServ's page opens in a new browser tab.

- **FlexServ's token box is already filled in** (shown as dots) with your
  session's token. For a gated Hugging Face model, enter your Hugging Face
  token in the box beside it.
- **Models you fetch** go to your models folder, and are there in your next
  session.
- **Closing the tab does not end the session.** Click **Connect** again to get back.
- **The session ends** when the job's run time is up, or when you click
  **Terminate Job**.

## 5. From your own programs

The session answers programs too, at its `https://` address, with the session
token as a bearer token. FlexServ's page shows both: open any of its curl
examples and copy it, or take the address and the token from
it. For example:

```bash
curl -H "Authorization: Bearer <token>" https://<session address>/v1/models
```

The README's "From your own programs" has an example with OpenAI's Python
library. Anyone with the token can use your session until it ends: treat it
like a password, and don't put it in a notebook you share.

## If something is wrong

- **No Connect button while the job is Running:** check step 2: the session
  token binding must name `OSP_APP_TOKEN`, exactly: not
  `APPTAINERENV_OSP_APP_TOKEN` or `SINGULARITYENV_OSP_APP_TOKEN`, which the
  launcher's own prefixes are. Then submit a new job.
- **Connect opens a page that says only "403 Forbidden":** the app did not
  receive the session token, so it made up its own and refuses the link.
  Check step 2 the same way.
- **The job fails at once, and its output says "cannot make a private
  network on this system":** this system does not allow what FlexServ's
  private network needs. Ask the system's operators, or OSP staff. Setting
  `OSP_PRIVATE_NET=0` in the environment variables starts FlexServ without it,
  with its ports open to everyone else on the node: only for testing, and
  never with models or data you would not want others to reach.
- **The job fails otherwise:** open **Output** and read the job's messages. A
  line starting `[session]`, `[supervise]`, `[private-net]`, `[flexserv]` or
  `[app]` says what stopped it.
- **Fetching a model fails, with an error about resolving a name:** on some
  systems (an AWS ParallelCluster, for one) containers under the run profile
  get no DNS server. Add `--bind /etc/resolv.conf:/etc/resolv.conf:ro` to the
  container launch arguments.
- **Fetching a model fails otherwise:** the compute node may have no internet
  access. Put the model in your models folder from a machine that has (a login
  node, say), or use the system's shared pool.
