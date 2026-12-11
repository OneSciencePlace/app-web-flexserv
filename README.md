# app-web-flexserv

[FlexServ](https://tapis-project.github.io/tutorials/Tapis_FlexServ/01b-running-flexserv/)
in a container: a server for AI models (language models, embeddings, speech
recognition, object detection and more) with a web page to manage and try
them, and an OpenAI-style API for your own programs. It runs models on the
machine's GPU, or on its CPU for small models.

This repository builds the image `ghcr.io/onescienceplace/app-web-flexserv`
and its Apptainer copy, `ghcr.io/onescienceplace/app-web-flexserv-sif`. Its
version is FlexServ's, `1.4.6`, with `-osp<n>` for OSP's changes
(`1.4.6-osp1`).

## Try it

You need Docker on an Intel or AMD machine. The image is large (FlexServ ships
CUDA and PyTorch); the first pull takes a while.

```bash
mkdir -p ~/flexserv-models
docker run --rm --user "$(id -u):$(id -g)" \
  -p 127.0.0.1:8080:8080 -e OSP_APP_BIND=0.0.0.0 \
  -v ~/flexserv-models:/app/models/private \
  ghcr.io/onescienceplace/app-web-flexserv:latest
```

Add `--gpus all` before the image name to use an NVIDIA GPU. Among the first
lines it prints is one like this:

```
[session] entry path: /?token=3f9c…
```

Open `http://localhost:8080` followed by that path, for example
`http://localhost:8080/?token=3f9c…`. FlexServ's page opens. The token is a
password for this one session: the container made it up because you did not
give it one, and anyone with the link can use the session, so don't share it.

Press Ctrl+C in the terminal to stop.

## Using FlexServ here

- **Models** live in two pools. The **private pool** is yours: models you
  fetch from FlexServ's page (from Hugging Face, a web address or Tapis Files)
  go there. The **public pool** holds models a system shares with everyone,
  read-only. In the example above the private pool is `~/flexserv-models`; on
  OSP, see [docs/osp-app-setup.md](docs/osp-app-setup.md). Without a private
  pool, fetched models are kept only for the current job.
- **Fetching a model needs internet access** from the machine the session runs
  on, which some clusters do not give. For a gated Hugging Face model, enter
  your Hugging Face token in the box at the top of FlexServ's page.
- **FlexServ's token box is filled in for you** with this session's token
  (shown as dots), so the curl examples on FlexServ's page are ready to copy.
- **Closing the tab does not end the session.** Open the link again to get
  back. The session ends when the job ends or is canceled.

## From your own programs

The session's address and its token work for programs too: send the token as
a bearer token. The easiest place to get both is any curl example on
FlexServ's page: it has the session's address and its token,
ready to run.

```bash
curl -H "Authorization: Bearer $TOKEN" https://<session address>/v1/models
```

With OpenAI's Python library:

```python
from openai import OpenAI
client = OpenAI(base_url="https://<session address>/v1", api_key=TOKEN)
reply = client.chat.completions.create(
    model="Qwen/Qwen3.5-0.8B",
    messages=[{"role": "user", "content": "Hello"}])
```

Locally the address is `http://localhost:8080`; on OSP it is the `https://`
address of your session
([docs/osp-app-setup.md](docs/osp-app-setup.md#5-from-your-own-programs)).
Treat the token like a password: anyone who has it can use your session until
it ends.

## On OSP

On OSP you start the app from the portal, which runs the container on a
cluster or cloud machine and gives you a private `https://` link. You don't
run any commands, and the link works only for your session.

To set the app up in a portal yourself, follow
[docs/osp-app-setup.md](docs/osp-app-setup.md). How OSP runs the image (the
run options, the private network, the tokens, the model pools) is in
[docs/osp-portal.md](docs/osp-portal.md).

## Settings

Set these with `-e NAME=value` (Docker) or `--env NAME=value` (Apptainer). On
OSP, put them in the app form's **Parameters** -> **Environment variables**
box, as `NAME=value`.

| Variable | Default | What it does |
|---|---|---|
| `BACKEND_DEFAULT_MODEL` | `Qwen/Qwen3.5-0.8B` | the model used when a request names none |
| `BACKEND_DEFAULT_EMBEDDING_MODEL` | `Qwen/Qwen3-Embedding-0.6B` | the same, for embeddings |
| `BACKEND_DEVICE` | `auto` | `auto`, `cuda` or `cpu` |
| `BACKEND_DTYPE` | `auto` | `auto`, `float16`, `bfloat16` or `float32` |
| `BACKEND_QUANTIZATION` | `none` | `none`, `bnb-4bit` or `bnb-8bit` |
| `BACKEND_MODEL_TIMEOUT` | `86400` | seconds a model may sit unused before it is unloaded |
| `PUB_MODEL_REPO`, `PRI_MODEL_REPO` | `/app/models/public`, `/app/models/private` | where the model pools are inside the container |
| `OSP_APP_PORT` | `8080` | the port the session is served on |

Every other FlexServ setting works the same way (`flexserv-gateway --help`
lists them). The full list, OSP's own settings included, is in
[docs/how-it-works.md](docs/how-it-works.md#variables).

## More documentation

| Document | For |
|---|---|
| [docs/build-your-own.md](docs/build-your-own.md) | making your own app from this one: models built in, settings of your own |
| [docs/local-testing.md](docs/local-testing.md) | building the image and running it on your own computer, with Docker or Apptainer |
| [docs/osp-app-setup.md](docs/osp-app-setup.md) | setting the app up in an OSP portal, step by step |
| [docs/osp-portal.md](docs/osp-portal.md) | how OSP runs the image: the run options, the private network, the tokens, the model pools, versions |
| [docs/osp-staff.md](docs/osp-staff.md) | for OSP staff: testing and validation before a release |
| [docs/how-it-works.md](docs/how-it-works.md) | the design: the gate, the private network, FlexServ's token, where files go |
| [OVERVIEW.md](OVERVIEW.md) | the short description shown to users |
| [app-template](https://github.com/OneSciencePlace/app-template) | the shared session files (`web/README.md`) and the rules every OSP app follows (`CONVENTIONS.md`) |

## Files

| File | What it is |
|---|---|
| `Dockerfile` | the image: FlexServ's own image, the gate's nginx, and the shared session files from `app-kit` |
| `entrypoint.sh` | starts FlexServ in its private network, the outbound proxy and the gate, and watches them |
| `.github/workflows/build-and-push.yml` | builds the image and its `.sif` on every commit to `main` and every release; the same file in every `app-*` repository |
| `docs/` | the documentation above |
