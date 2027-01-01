# How it compares

This page sets Bloodman beside other tools, first its sandboxes and then its containers. All tests are from 1 January 2027, on one cloud machine with Ubuntu 24.04, 4 CPUs and cgroup v1.

## Sandboxes

Giving an agent a virtual machine with its own kernel, a closed network and hidden API keys is not unique to Bloodman. Docker Sandboxes, microsandbox and E2B also use virtual machines and can keep keys outside.

Bloodman is young. It needs root, runs only on Linux x86-64, has no snapshots, and has had no security review. If you need any of those today, choose another one.

There is no number for the speed of its sandboxes yet. So far they have only run on an emulated processor.

### What we tested

The same script ran in four of them. It had one server it was allowed to reach, one it was not, a secret file outside the project, and a made-up API key.

| The agent tries to | Bloodman | gVisor | sandbox-runtime | Plain Docker |
| --- | --- | --- | --- | --- |
| Use your machine's kernel directly | Blocked | Blocked | Possible | Possible |
| Read a file outside the project | Blocked | Blocked | Possible | Blocked |
| Reach a server that is not allowed | Blocked | Possible | Blocked | Possible |
| Reach it while ignoring the proxy | Blocked | Possible | Blocked | Possible |
| See the real API key | Blocked | Possible | Blocked | Possible |
| Plant a Git hook in the project | Blocked | Possible | Blocked | Possible |

How each was set up:

- **Bloodman** ran with one shared directory, one allowed host and `--key`. Its first run failed the last check. We fixed that and tested the hook again.
- **gVisor and Docker** ran with their defaults. Neither has a list of allowed hosts of its own.
- **sandbox-runtime** ran with its optional hiding of keys turned on. Reading outside the project is its default, and can be denied.

The versions were Docker 29.10.2 with runc 1.5.3, gVisor release-20261231.0, and sandbox-runtime 0.0.84.

> [!NOTE]
> These are checks of normal behaviour, not attempts to break out. They don't show that a sandbox holds against an attacker.

### What others say of themselves

This comes from each project's documentation. We did not test it.

| | Isolation | Network at first | Keys outside | Runs on |
| --- | --- | --- | --- | --- |
| [Docker Sandboxes](https://docs.docker.com/ai/sandboxes/security/isolation/) | Virtual machine | You choose: open, balanced or locked down | Yes | macOS, Windows, Ubuntu |
| [microsandbox](https://github.com/superradcompany/microsandbox) | Virtual machine | Internet open, private networks closed | Yes | macOS, Windows, Linux |
| [E2B](https://github.com/e2b-dev/infra) | Virtual machine | Open, can be limited by host | Yes | Its cloud, or your Linux server |
| [Kata Containers](https://github.com/kata-containers/kata-containers) | Virtual machine | Left to the container engine | Not part of it | Linux |

There is another sandbox with a working version in Blood, [bloodbox](https://github.com/tonychang04/bloodbox). It calls itself an experiment.

## Containers

### In the place of runc

Docker, Podman and containerd start containers through `runc`. We put Bloodman in its place and compared:

| Under | Checks passed |
| --- | --- |
| Docker 29.10.2 | 45 of 45 |
| Podman 4.9.3 | 41 of 41 |
| containerd 2.4.3, with pods over the interface Kubernetes uses | 36 of 36 |

We also gave 65 everyday commands to `bloodman` and `docker`. 64 gave the same answer. The missing one is `cp`.

### Speed

Medians, in milliseconds unless it says otherwise. Less is better, except for the port.

| | Bloodman | Docker | Podman |
| --- | --- | --- | --- |
| Start, run `true`, remove, without a network | 9 | 141 | 216 |
| The same with the usual network | 70 | 218 | 456 |
| `exec` in a running container | 3 | 69 | 127 |
| 20 containers at once, until the last ended | 320 | 2,100 | 2,000 |
| Data through a published port | 1.9 GB/s | 2.4 GB/s | 2.1 GB/s |
| Memory of the engine, no containers | 0 | 149 MB | 0 |
| Memory of the engine, 10 idle containers | 21 MB | 212 MB | 4 MB |

Part of the gap in starting is work that Bloodman doesn't do. Docker and Podman also handle events, health checks, plugins and names between containers. Programs inside run on the same kernel, so we expect no difference there, and did not measure it.

Measure it on your own machine with `sudo bash e2e/bench.sh out/bloodman`.
