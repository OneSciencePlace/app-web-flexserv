# Building your own app on app-web-flexserv

How to make an app of your own from this one: FlexServ with your settings, or
with a model built in. The rules every OSP app follows are in
[app-template's `CONVENTIONS.md`](https://github.com/OneSciencePlace/app-template/blob/main/CONVENTIONS.md);
how this image works is in [how-it-works.md](how-it-works.md).

## Often you need no image of your own

FlexServ's settings are environment variables (`BACKEND_DEFAULT_MODEL`,
`BACKEND_DEVICE`, `BACKEND_QUANTIZATION`, …; `flexserv-gateway --help` lists
them all). In an OSP portal they go in the app form's **Parameters** ->
**Environment variables**, one `NAME=value` per line
([osp-app-setup.md](osp-app-setup.md)). A different default model, CPU only, a
quantized model: all of it is an app definition, not a new image.

Models, too, need no image: they come from the pools (a system's shared pool,
the user's own folder), or the user fetches them from FlexServ's page.

## A model built into the image

Build a model in when the app must work without internet access and without a
pool, for a course with one fixed model, say. It makes the image (and its
`.sif`) larger by the model's size.

1. Copy this repository's files into a new repository, named
   `app-web-flexserv-<what it is>`.
2. In the `Dockerfile`, after the package step, download the model at build
   time into a folder under `/app` and make it readable:

   ```dockerfile
   RUN /app/venvs/flexserv/bin/python -c "from huggingface_hub import snapshot_download; \
         snapshot_download('Qwen/Qwen3.5-0.8B', local_dir='/app/models/builtin/Qwen3.5-0.8B', \
                           revision='<a commit hash, for a reproducible build>')" \
       && chmod -R a+rX /app/models/builtin
   ```

3. Point the public pool at it, so FlexServ finds it without a bind:
   `ENV PUB_MODEL_REPO=/app/models/builtin` (a system's own shared pool,
   bound over `/app/models/public`, is then no longer used), and set
   `BACKEND_DEFAULT_MODEL` to the model's name in the pool. FlexServ indexes
   a pool when it starts (its page's **Rebuild Index** does it by hand); check
   in a local run that the model appears under **Models**.
4. Change `README.md`, `OVERVIEW.md` and `docs/` to describe your app, and
   test it ([local-testing.md](local-testing.md)).

Nothing may be downloaded at run time on a system without internet access, and
a `.sif` is read-only: whatever the app needs must be in the image or in a
pool.

## Your own settings

Defaults of your own go in the `Dockerfile` as `ENV` lines
(`ENV BACKEND_DEFAULT_MODEL=…`). Don't change `entrypoint.sh`'s secrets, the
private network or the gate's settings: they are what keeps a session's
FlexServ out of reach of other sessions.

## Test it, publish it

Build and run it locally first ([local-testing.md](local-testing.md)). Then
create its repository under `OneSciencePlace` on GitHub and push: the shared
workflow (`.github/workflows/build-and-push.yml`, never edited) builds the
image and its `.sif` and publishes both to `ghcr.io/onescienceplace/`. A git
tag `v<version>` makes a release; the version follows FlexServ's with
`-osp<n>` (CONVENTIONS.md §1).

## Keeping up with app-web-flexserv

A fix to the shared session files reaches this image when its first `FROM`
line names a new kit, and reaches yours when you copy that line. A new FlexServ
is a new second `FROM` line ([osp-staff.md](osp-staff.md#keeping-up-with-flexserv)).
