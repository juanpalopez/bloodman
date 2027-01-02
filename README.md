<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/brand/readme-banner-dark.svg">
  <img src="assets/brand/readme-banner-light.svg" alt="bloodman: containers and agent sandboxes, written in Blood" width="100%">
</picture>

Bloodman runs containers, and sandboxes for AI agents, on Linux and on a Mac. It is a single program written in [Blood](https://blood-lang.org), with no background service and no C code of its own.

> [!WARNING]
> Bloodman is at version 0.2.0 and has had **no outside security audit**. It isn't ready for hostile code. [Security and limits](docs/security.md) says what is missing and untested.

![A sandbox reaches allowed hosts through a proxy that adds the API key, and is refused everything else](docs/images/sandbox.svg)

Install it on Linux, then run a container:

```bash
curl -fsSL https://github.com/juanpalopez/bloodman/releases/latest/download/install.sh | sh
bloodman run --rm alpine echo hello
```

With Homebrew on a [Mac](docs/mac.md) with Apple silicon:

```bash
brew install juanpalopez/tap/bloodman
bloodman run --rm alpine echo hello
```

[Install](docs/install.md) says what you need and how to build Bloodman yourself. Later, `bloodman upgrade` gets the newest version. On Linux it runs [with or without root](docs/install.md#without-root). Next, run [your first container](docs/containers.md) or [your first sandbox](docs/sandboxes.md).

## What it does

| You want to | Use | Read |
| --- | --- | --- |
| Run an image from Docker Hub or another registry | `bloodman run` | [Containers](docs/containers.md) |
| Build an image from a Dockerfile and push it | `bloodman build`, `bloodman push` | [Build and push](docs/build.md) |
| Let an AI agent work on a project without giving it your machine | `bloodman sandbox run` | [Sandboxes](docs/sandboxes.md) |
| Run Claude Code or another agent that way | `bloodman sandbox run --key anthropic` | [Run an AI agent](docs/agents.md) |
| Let an agent start and use sandboxes itself | `bloodman mcp` | [Let an agent use Bloodman](docs/operate.md) |
| Use it as the runtime underneath Docker | `bloodman-runc` | [Use it under Docker](docs/docker.md) |
| Use it on the nodes of a cluster | `bloodman-runc` | [Use it under Kubernetes and Nomad](docs/kubernetes.md) |
| Start a container from an OCI bundle | `bloodman oci run` | [OCI runtime](docs/oci.md) |
| Read a container runtime written in Blood | the source | [For people who write Blood](docs/blood.md) |

[How it compares](docs/compare.md) sets it beside Docker, Podman and other sandboxes, in graphs.

## Container or sandbox?

Both start from the same images. They differ in what stands between the program and your machine.

| | Container | Sandbox |
| --- | --- | --- |
| Kernel | Yours, shared | Its own, in a virtual machine |
| Your files | Only the volumes you name | One directory, by default the current one |
| Network | Open, unless you turn it off | Closed, except for hosts you allow |
| API keys | Visible inside if you pass them | Can stay outside, added by a proxy |
| Use it for | Services and tools you trust | Programs that decide for themselves what to run |

## See it

[Heartbeat](showcase/heartbeat/README.md) starts a thousand containers that have to find one heartbeat. You kill some by dragging over the logo, and it heals.

## License

[Apache 2.0](LICENSE). Copyright 2026-2027 Juan Pablo Lopez. The fonts of the documentation site, Inter and JetBrains Mono, are under the [SIL Open Font License](assets/fonts).
