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

We can't say how fast Bloodman's sandboxes are, because we haven't measured it.

## Containers

### Starting

![Start a container: Bloodman 71 ms, Docker 258 ms. Start one without a network: Bloodman 13 ms, Docker 176 ms, containerd 105 ms. Run a command in a running container: Bloodman 4.3 ms, Docker 77 ms, containerd 38 ms.](images/compare-start.svg)

![Start 20 containers at once: Bloodman 0.4 s, Docker 2.0 s.](images/compare-many.svg)

Less is better. The bar is the median, and the thin line goes from the fastest to the slowest run. Docker and Podman also handle events, health checks, plugins and names between containers, which Bloodman doesn't. We haven't measured where the difference comes from. containerd's own command, `ctr`, sets up no network, so it isn't in the first graph.

### Beside Podman

Podman is on a chart of its own, because we measured it on a second machine. Don't compare these bars with the ones above.

![Start a container: Bloodman 58 ms, Podman 133 ms. Start one without a network: Bloodman 18 ms, Podman 93 ms. Run a command in a running container: Bloodman 5.6 ms, Podman 89 ms. Start 20 containers at once: Bloodman 0.6 s, Podman 1.8 s.](images/compare-podman.svg)

That was as root. Many people run Podman without root, and there it starts a container faster, in 103 ms. Bloodman took 59 ms.

Until 2 January 2027 this page said 469 ms for Podman. That was with runc, because Podman's usual runtime, crun, didn't work on the first machine. It made Podman look slower than it normally is.

### Hundreds at once

How long until the last one runs, when many are started together:

![196 containers, usual network: Bloodman 2.2 s, Docker 8.4 s. 990 containers, no network: Bloodman 4.3 s, Docker 48.8 s.](images/compare-race.svg)

Without a network is the best case for Bloodman. With one, the gap is much smaller. We didn't run this one with Podman, and [the conditions](#how-we-tested) are below.

The containers are those of [Heartbeat](../showcase/heartbeat/README.md), which has the code, so you can run the race yourself.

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

On 1 January 2027, on a cloud machine with Ubuntu 24.04, 4 virtual CPUs (Xeon, 2.1 GHz), 15 GB and cgroup v1. Other machines give other numbers.

- **Versions:** Docker 29.10.2, Podman 4.9.3, containerd 2.4.3, runc 1.5.3, gVisor release-20261231.0, sandbox-runtime 0.0.84, Bloodman 0.1.0.
- **Podman's times** are from 2 January and a second machine: Ubuntu 24.04, 4 virtual CPUs (AMD EPYC 9V74), 16 GB and cgroup v2, with Podman 4.9.3, its usual runtime crun and Bloodman 0.1.2.
- **Podman's ports and memory** are from the first machine, where it ran with runc, because crun refuses that machine's mix of cgroup versions. We expect no difference there, but haven't measured it.
- **Everything ran as root,** except sandbox-runtime and the two times that say otherwise.
- **Runs:** 60 for a start or a command, 9 for 20 containers and for ports, 3 for memory. A start is `run --rm alpine true`, so this measures the engine and not what runs inside.
- **Hundreds at once** ran on a cloud machine with 4 processors, 16 GB and cgroup v1, against Docker only. Both got the same `run -d` command for each container, eight at a time, in three rounds that took turns.
- **The machine is shared, and its speed drifts.** A second pass was up to 27% slower for most tests. The ratios held: in four passes, Docker took 4.0, 3.8, 3.6 and 3.8 times as long as Bloodman for a start. The last pass was on the finished 0.1.0, and Bloodman's memory is from that one.
- **Memory** is that of the engine, without the programs in the containers. With no containers, Docker takes 162 MB, containerd 44 MB, and Bloodman and Podman none.
- **In sandboxes,** Bloodman had one shared directory, one allowed host and `--key`.

The numbers are in [benchmarks.json](images/benchmarks.json). To measure on your own machine, with all the tools installed:

```bash
sudo bash e2e/bench.sh out/bloodman
sudo bash e2e/docker.sh out/bloodman   # also podman.sh, containerd.sh and compare.sh
```
