---
title: How it compares
description: "Bloodman beside Docker, Podman and other sandboxes, in graphs."
order: 90
group: Know it
---

# How it compares

Bloodman beside other tools, as sandboxes first and then as containers. Each graph is from our own tests, and [how we tested](#how-we-tested) has the machine, the versions and the limits of these numbers.

## Sandboxes

We let the same script try six things in four tools. It had one server that it was allowed to reach, and a made-up API key.

![Six things an agent tried. Bloodman blocked all six, sandbox-runtime four, gVisor two and plain Docker one.](images/compare-probe.svg)

> [!NOTE]
> These are checks of normal behaviour, not attempts to break out. They don't show that a sandbox holds against an attacker.

gVisor and Docker ran with their defaults, which leave the network open. They have no list of allowed hosts of their own. sandbox-runtime lets programs read all files unless you deny it, and hides keys only if you turn that on, as we did.

### Others with a virtual machine

An own kernel, a closed network and hidden keys are not unique to Bloodman. These also use virtual machines. We couldn't run them, so this is what their documentation says.

| | Network at first | Keys outside | Runs on |
| --- | --- | --- | --- |
| **Bloodman** | Closed | Yes | Linux on x86-64, as root |
| [Docker Sandboxes](https://docs.docker.com/ai/sandboxes/security/isolation/) | You choose: [all, balanced or none](https://docs.docker.com/reference/cli/sbx/policy/init/) | Yes | macOS, Windows, Ubuntu |
| [microsandbox](https://github.com/superradcompany/microsandbox) | Internet open, private networks closed | Yes | macOS, Windows, Linux |
| [E2B](https://github.com/e2b-dev/infra) | Open, can be limited by host | Yes | Its cloud, or your Linux server |
| [Kata Containers](https://github.com/kata-containers/kata-containers) | Left to the container engine | Not part of it | Linux |

Choose one of them if you need macOS, Windows, a sandbox without root, or snapshots. Bloodman has none of these, and no security review. [bloodbox](https://github.com/tonychang04/bloodbox) also has a version in Blood, and calls itself an experiment.

We can't say how fast Bloodman's sandboxes are. They have only run on an emulated processor so far.

## Containers

### Starting

![Start without a network: Bloodman 9 ms, Docker 141 ms, Podman 216 ms. Start with the usual network: Bloodman 70 ms, Docker 218 ms, Podman 456 ms. Run a command in a running container: Bloodman 3 ms, Docker 69 ms, Podman 127 ms.](images/compare-start.svg)

![Start 20 containers at once: Bloodman 0.32 s, Docker 2.1 s, Podman 2.0 s.](images/compare-many.svg)

Less is better. Part of the gap is work that Bloodman doesn't do: Docker and Podman also handle events, health checks, plugins and names between containers.

### In the place of runc

Docker, Podman and containerd leave the last step of a start to a smaller program, often `runc`. We put Bloodman there and compared what containers saw and did.

![Checks that gave the same answer as runc: 45 of 45 under Docker, 41 of 41 under Podman, 36 of 36 under containerd.](images/compare-same.svg)

Docker and Podman also start containers faster with it:

![docker run: 99 ms with Bloodman, 141 ms with runc. podman run: 86 ms with Bloodman, 216 ms with runc.](images/compare-under.svg)

[Use it under Docker](docker.md) shows how to set that up.

### Where Bloodman is behind

![Data through a published port: Bloodman 1.9 GB/s, Docker 2.4 GB/s, Podman 2.1 GB/s. Memory for 10 idle containers: Bloodman 21 MB, Docker 212 MB, Podman 4 MB.](images/compare-behind.svg)

Published ports are slower than with both others, and each container takes more memory than with Podman. Of 65 everyday commands, 64 gave the same answer as Docker's. The missing one is `cp`, and [more is missing](security.md#what-is-missing) that we didn't count.

## How we tested

On 1 January 2027, on one cloud machine with Ubuntu 24.04, 4 CPUs, 15 GB and cgroup v1. Other machines give other numbers.

- **Versions:** Docker 29.10.2, Podman 4.9.3, containerd 2.4.3, runc 1.5.3, gVisor release-20261231.0, sandbox-runtime 0.0.84, Bloodman 0.1.0.
- **Podman ran with runc.** Its usual runtime, crun, refuses this machine's mix of cgroup versions.
- **Times are medians:** of 30 runs for one container or command, and of 5 for 20 containers and for ports. A start is `run --rm alpine true`. The graph for Docker and Podman with Bloodman is without a network.
- **Memory** is that of the engine, without the programs in the containers. With no containers, Docker takes 149 MB, and Bloodman and Podman take none.
- **In sandboxes,** Bloodman had one shared directory, one allowed host and `--key`.

To measure on your own machine, with all the tools installed:

```bash
sudo bash e2e/bench.sh out/bloodman
sudo bash e2e/docker.sh out/bloodman   # also podman.sh, containerd.sh and compare.sh
```
