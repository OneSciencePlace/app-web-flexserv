# app-web-flexserv: for OSP staff

What OSP staff test and validate before OSP offers this image, and when. The
procedures are in OSP's internal `osp-ops` repository
(`runbooks/validate-system.md`, with the scripts in `tools/`); this page has
what is particular to this image. How OSP runs the image is in
[osp-portal.md](osp-portal.md); how to set it up in the portal, in
[osp-app-setup.md](osp-app-setup.md).

## Validation

An interactive app is offered on a system only when three validations pass,
each recorded in OSP's internal `osp-ops` repository
(`inventory/validations.yml`):

| Part | What it shows | When |
|---|---|---|
| A, the system | the profile keeps a session's private places private there; for this app also that the system allows unprivileged user and network namespaces | per system, and after a change to its runtime or kernel |
| B, the image | the image keeps everything there, apart from its one authenticated listener, and starts, stops and cleans up properly; FlexServ's ports are in a private network, not on the node's | every new digest |
| C, the pairing | this image works on that system, with its additions (`--nv`, the model pools), through the Satellite proxy | after either side changes |

Where sessions share an account, users are told so (the notice is in
`CONVENTIONS.md` §2a).

## Testing before a release

This repository has no tests of its own beyond running it
([local-testing.md](local-testing.md)). On the branch image (`sha-<short>`),
then again on the release:

1. **A session under the profile** ([local-testing.md](local-testing.md#run-with-apptainer-as-osp-does)):
   only the gate listens on the node's network (`ss -ltn`); FlexServ's page
   opens through the gate; a request with the session token as a bearer
   token works, one without it gets `403`; a model loads and answers; the
   job log holds no token.
2. **Part B**, from an `osp-ops` checkout, as `--kind web`. Its options for
   this image (the program name for the lifecycle rows, a check that
   FlexServ's ports are in a network namespace of their own, the bearer
   path) are not settled yet (osp-ops plan §3.9, FS-9); until they are, run
   part B by hand from the runbook and record what the automated run cannot
   check.
3. **On a GPU system**, a session with `--nv` and a model on the GPU (part C).

The order of a release, and what every repository runs: `osp-ops`,
`runbooks/validate-system.md`, "What to run, per repository".

## Keeping up with FlexServ

The base image is FlexServ's author's (`zhangwei217245/flexserv-transformers`
on Docker Hub), pinned by digest in the `Dockerfile`. For a new FlexServ
release: read its digest (`docker buildx imagetools inspect <image>:<version>`),
put the version and digest on the `FROM` line, check what changed in
`flexserv-gateway --help` (new settings, paths it writes, how it
authenticates) against `entrypoint.sh`, and release it as `<version>-osp1`.
