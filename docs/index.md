# Bloodman

Bloodman runs containers, and sandboxes for AI agents, on Linux. It is a single program written in [Blood](https://blood-lang.org), with no background service to keep running.

![A sandbox reaches allowed hosts through a proxy that adds the API key, and is refused everything else](images/sandbox.svg)

```console
$ sudo bloodman run --rm alpine echo hello
hello
```

> [!WARNING]
> Bloodman is at version 0.1.0 and has had no security review. Don't rely on it yet to hold hostile programs. [Security and limits](security.md) says what is known to be missing.

## What it does

| You want to | Use | Read |
| --- | --- | --- |
| Run an image from Docker Hub or another registry | `bloodman run` | [Containers](containers.md) |
| Let an AI agent work on a project without giving it your machine | `bloodman sandbox run` | [Sandboxes](sandboxes.md) |
| Run Claude Code or another agent that way | `bloodman sandbox run --key anthropic` | [Run an AI agent](agents.md) |
| Use it as the runtime underneath Docker | `bloodman-runc` | [Use it under Docker](docker.md) |
| Start a container from an OCI bundle | `bloodman oci run` | [OCI runtime](oci.md) |

## Container or sandbox?

Both start from the same images. They differ in what stands between the program and your machine.

| | Container | Sandbox |
| --- | --- | --- |
| Kernel | Yours, shared | Its own, in a virtual machine |
| Starts in | Well under a second | 4 to 5 seconds without `/dev/kvm`; not measured with it |
| Your files | Only the volumes you name | One directory, by default the current one |
| Network | Open, unless you turn it off | Closed, except for hosts you allow |
| API keys | Visible inside if you pass them | Can stay outside, added by a proxy |
| Use it for | Services and tools you trust | Programs that decide for themselves what to run |

Start with [Install](install.md), then run [your first container](containers.md) or [your first sandbox](sandboxes.md).
