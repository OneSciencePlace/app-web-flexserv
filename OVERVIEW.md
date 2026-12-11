# FlexServ

## What it is

A server for AI models that runs on a remote machine, with a web page to
manage and try them and an API for your own programs. Language models,
embeddings, speech recognition, image and object detection models: FlexServ
loads them from a pool of models, or fetches them from Hugging Face, and
serves them on the machine's GPU, or on its CPU for small models.

The web page shows the machine's CPU, GPU and memory use, the models you have
and the ones loaded, and has a panel for each kind of request, so you can try
a model before you write any code. Your own programs talk to the same server
through an OpenAI-style API.

## Use cases

- Running an open model on a cluster's GPUs, close to the data, with nothing
  sent to an outside provider.
- Trying several models side by side on the same questions before choosing
  one.
- Giving a script or a notebook elsewhere an API to call during a session,
  with a token that only your session accepts.
- Teaching and workshops, where everyone gets the same models and the same
  interface.

## What's included

- FlexServ, at a fixed version: its gateway and web page, and its
  Transformers backend, with CUDA and PyTorch.
- A private, single-user session, reached through a link that only you have;
  the same session's token works for your programs.
- Two pools of models: a shared one a system may offer, read-only, and your
  own, where models you fetch are kept.

## Where it can run

- **On your own computer**, through Docker, with or without an NVIDIA GPU.
- **On a research cluster**, through Apptainer/Singularity, as an interactive
  job on a compute node.
- **Through a science gateway**, which handles starting the session and gives
  you the link to open.

It runs under an ordinary user account, with no special privileges, and uses a
single network port, protected by a secret unique to the session. FlexServ's
own servers run in a private network that only the session can reach.

On some systems, sessions run under an account shared with other users of the
portal. Each session is kept apart from the others, but they are not separate
accounts, so do not use these sessions for sensitive data.

## Getting started

Start the container; it prints a private link. Open that in a browser and
FlexServ's page appears. Fetch a model, or pick one from the pool, and try it
in one of the test panels.

Through a gateway the link is handed to you directly, and there is nothing to
run by hand.

Fetching models needs internet access from the machine the session runs on,
which some clusters do not give; a system may offer a shared pool of models
instead.
