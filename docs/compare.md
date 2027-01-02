---
title: How it compares
description: "Bloodman beside Docker, Podman and other sandboxes, in graphs."
order: 90
group: Know it
---

# How it compares

Bloodman beside other tools, as sandboxes first and then as containers. Each graph is from our own tests, and [how we tested](#how-we-tested) has the machine, the versions and the limits of these numbers.

## Sandboxes

What does each tool protect from an agent? We ran the same script in four of them, and it tested these six protections.

![Six protections. Bloodman has all six, sandbox-runtime four, gVisor two and plain Docker one.](images/compare-probe.svg)

- **The real API key stays out:** the agent only gets a placeholder. A proxy on your machine puts the real key into its requests to that API.
- **Git hooks can't be changed:** hooks are scripts that Git runs by itself, for example when you commit. An agent that could add one to your project could run commands on your machine later.

> [!NOTE]
> These are checks of normal behaviour, not attempts to break out. They don't show that a sandbox holds against an attacker.

gVisor and Docker ran with their defaults, which leave the network open. They have no list of allowed hosts of their own. sandbox-runtime lets programs read all files unless you deny it, and hides keys only if you turn that on, as we did.

### Others with a virtual machine

An own kernel, a closed network and hidden keys are not unique to Bloodman. These also use virtual machines. We couldn't run them, so this is what their documentation says.

| | Network at first | Keys outside | Runs on |
| --- | --- | --- | --- |
| **Bloodman** | Closed | Yes | Linux, and Macs with Apple silicon |
| [Docker Sandboxes](https://docs.docker.com/ai/sandboxes/security/isolation/) | You choose: [all, balanced or none](https://docs.docker.com/reference/cli/sbx/policy/init/) | Yes | macOS, Windows, Ubuntu |
| [microsandbox](https://github.com/superradcompany/microsandbox) | Internet open, private networks closed | Yes | macOS, Windows, Linux |
| [E2B](https://github.com/e2b-dev/infra) | Open, can be limited by host | Yes | Its cloud, or your Linux server |
| [Kata Containers](https://github.com/kata-containers/kata-containers) | Left to the container engine | Not part of it | Linux |

Choose one of them if you need Windows or snapshots. Bloodman has neither, and has had no outside security audit. [bloodbox](https://github.com/tonychang04/bloodbox) also has a version in Blood, and calls itself an experiment.

A new Bloodman sandbox took 1.3 s until its first command had answered, with one allowed site, as root and without. Asked for over `bloodman mcp` without root, it took 2.0 s. We haven't measured the others.

## Containers

### Starting

![Start a container: Bloodman 58 ms, Docker 199 ms, Podman 133 ms. Start one without a network: Bloodman 18 ms, Docker 134 ms, Podman 93 ms. Run a command in a running container: Bloodman 5.6 ms, Docker 58 ms, Podman 89 ms.](images/compare-start.svg)

![Start 20 containers at once: Bloodman 0.6 s, Docker 1.8 s, Podman 1.8 s.](images/compare-many.svg)

Less is better. The bar is the median, and the thin line goes from the fastest to the slowest run. Docker and Podman also handle events, health checks, plugins and names between containers, which Bloodman doesn't. We haven't measured where the difference comes from.

### Hundreds at once

How long until the last one runs, when many are started together:

![196 containers, usual network: Bloodman 5.5 s, Docker 12.9 s, Podman 12.5 s. 990 containers, no network: Bloodman 10.8 s, Docker 56.6 s, Podman 64.6 s.](images/compare-race.svg)

### Without root

The graphs above are as root. These are the same tests without it:

| | Bloodman | Docker | Podman |
| --- | --- | --- | --- |
| Start a container | 59 ms | 240 ms | 103 ms |
| Start one without a network | 34 ms | 168 ms | 98 ms |
| Run a command in a running container | 13 ms | 58 ms | 94 ms |
| Start 20 at once | 0.5 s | 1.8 s | 1.3 s |
| Start 196 at once | 4.4 s | 12.1 s | 6.8 s |
| Start 990 at once, no network | 16.3 s | 58.8 s | 55.5 s |

### What we said before

Until 2 January 2027 this page showed times from an older kind of machine, with cgroup v1. Most current systems have cgroup v2, so we measured again there.

- **Podman looked slower than it is.** We gave 469 ms for a start. That was with runc, because Podman's usual runtime, crun, didn't work on that machine.
- **The gap to Docker was wider for hundreds of containers.** For 990 we gave 4.3 s against 48.8 s, which is 11 times. Here it is 5 times as root, and 3.6 times without. For 196 it was 2.2 s against 8.4 s.
- **A single start took 71 ms,** against Docker's 258 ms. The ratio is about the same here.

### In the place of runc

Docker, Podman and containerd leave the last step of a start to a smaller program, often `runc`. We put Bloodman there and compared what containers saw and did. Podman usually has `crun` there, but ran with `runc` in this test.

![Checks that gave the same answer as runc: 45 of 45 under Docker, 41 of 41 under Podman, 36 of 36 under containerd.](images/compare-same.svg)

On cgroup v2 with systemd, as on most current distributions, the results were 45 of 45, 41 of 41 and 38 of 38. That was in a virtual machine, so we measured no speed there.

Docker and containerd also start containers faster with it, here without a network:

![docker run: with Bloodman 129 ms, with runc 176 ms. ctr run (containerd): with Bloodman 86 ms, with runc 105 ms.](images/compare-under.svg)

We haven't measured it under Podman against `crun`. [Use it under Docker](docker.md) shows how to set that up.

### Ports and memory

![Data through a published port: Bloodman 2.5 GB/s, Docker 2.6 GB/s, Podman 2.1 GB/s. Memory of the engine for 10 idle containers: Bloodman 30 MB, Docker 213 MB, Podman 4 MB, containerd 101 MB.](images/compare-ports-memory.svg)

Through a published port, Bloodman is a little slower than Docker, and here it was ahead of Podman 4.9. Memory is its weak spot against Podman: each idle container takes about seven times as much.

### Commands

Of 65 everyday commands, 64 gave the same answer as Docker's. The missing one is `cp`, and [more is missing](security.md#what-is-missing) that we didn't count.

## How we tested

We used two kinds of cloud machine, both with Ubuntu 24.04 and 4 virtual CPUs. Other machines give other numbers, so only compare bars within one graph.

**Starting, hundreds at once and without root:** 2 January 2027, on GitHub's machines with an AMD EPYC 9V74, 16 GB and cgroup v2.

- **Versions:** Bloodman 0.1.2, Docker 29.10.2 with runc, Podman 4.9.3 with crun.
- **Runs:** 60 for a start or a command, 9 for 20 containers, 3 for hundreds. A start is `run --rm alpine true`, so this measures the engine and not what runs inside.
- **Hundreds at once** were started with `run -d`, eight at a time, in rounds that took turns. For 990, we raised the system's limit of key rings for a user (`kernel.keys.maxkeys=20000`). With the usual limit, Docker and Podman without root stop after 196.
- **Sandboxes** were started 12 times each way, on an AMD EPYC 9V45 with `/dev/kvm`.

**Everything else:** 1 January 2027, on a machine with a Xeon at 2.1 GHz, 15 GB and cgroup v1, as root except for sandbox-runtime.

- **Versions:** Docker 29.10.2, Podman 4.9.3, containerd 2.4.3, runc 1.5.3, gVisor release-20261231.0, sandbox-runtime 0.0.84, Bloodman 0.1.0.
- **Podman ran with runc there,** because crun refuses that machine's mix of cgroup versions. We expect no difference for ports and memory, but haven't measured it.
- **Runs:** 60 for a start in the place of runc, 9 for ports, 3 for memory.
- **Memory** is that of the engine, without the programs in the containers. With no containers, Docker takes 162 MB, containerd 44 MB, and Bloodman and Podman none.
- **In sandboxes,** Bloodman had one shared directory, one allowed host and `--key`.

The numbers are in [benchmarks.json](images/benchmarks.json). To measure on your own machine, with all the tools installed:

```bash
sudo bash e2e/bench.sh out/bloodman
sudo bash e2e/docker.sh out/bloodman   # also podman.sh, containerd.sh and compare.sh
```
