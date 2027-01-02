---
title: How it works
description: "The three layers, from an image to a running sandbox."
order: 110
group: Know it
---

# How it works

Bloodman is one program in three layers. Each layer uses the one below it.

| Layer | Command | Does |
| --- | --- | --- |
| Sandbox | `bloodman sandbox` | Builds a virtual machine from an image and runs it in a container |
| Engine | `bloodman run`, `pull`, `ps` ... | Images, file systems, networks, ports and logs |
| Runtime | `bloodman oci` | Turns a `config.json` into isolated processes |

It has no C code of its own. It has two dependencies: the `yaml` package of the Blood project, which can reach neither files nor the network, and [Cardio](https://github.com/juanpalopez/cardio), which waits for many connections at once. It calls Linux directly.

## No daemon

Each container has a small process beside it, its keeper. The keeper writes the log, notices the end and cleans up. The commands find containers by reading files, so nothing else has to run. If the container publishes ports, two more processes carry their connections. They run as a user that owns nothing and have no rights.

If a keeper is killed, its container loses its log and ports, and other containers are not affected.

## From image to container

1. **Download.** `curl` fetches the layers, four at a time. Bloodman checks each against its digest as it unpacks.
2. **Stack.** The layers are mounted read-only on top of each other with overlayfs, and the container's own changes go into a directory above them. Containers of the same image share its layers.
3. **Isolate.** The runtime makes new namespaces, applies the limits with cgroups (v1 or v2), moves into the new root, drops capabilities and loads the system call filter.
4. **Connect.** A virtual cable joins the container to a bridge called `bloodman0`.
5. **Start.** The program replaces the last piece of Bloodman in the container.

## Without root

An ordinary user may not mount, make networks or change a process to another user. Linux allows it inside a user namespace, where you count as root and the other users are numbers from `/etc/subuid`.

Bloodman makes one such namespace for all your containers, with a small process that holds it, and the bridge is in there too. `pasta` takes the traffic from there to the outside. Limits are set through your own systemd. Everything else is the same as above, and [Security](security.md#without-root) says what it means for you.

## Inside a sandbox

![A sandbox reaches allowed hosts through a proxy that adds the API key, and is refused everything else](images/sandbox.svg)

The image is turned into a disk once, and all sandboxes of that image share it. Each writes its changes to a small disk of its own.

Bloodman then starts QEMU in a container with no network and no capabilities, as the user who owns the workspace, or as a user that owns nothing if none is shared. A program that broke out of the virtual machine would land there.

Inside, the same `bloodman` file runs as the first process. It mounts the disk and the workspace, then waits for commands. `bloodman exec` reaches it over serial lines, not over a network. Twelve commands can run at the same time.

The project's `.git` is mounted read-only around QEMU, so nothing in the virtual machine can change it. Inside, a layer on the sandbox's disk takes what Git writes.

The virtual network card leads to one address, `bloodman.internal`. Behind it is the proxy, which runs on your machine and handles each connection in this order:

1. Read which host is wanted. Nothing inside an encrypted connection is opened.
2. Compare it with the list, which is read anew each time.
3. Write the decision to the log.
4. Look up the name, and refuse addresses of your machine and local networks.
5. Connect, and pass the bytes on.

Requests to `/anthropic/...` and other keys take a second path. The proxy replaces the key header with the real key and sends the request on over HTTPS with `curl`. The key reaches `curl` through a pipe, so it doesn't show in the list of processes.

## On a Mac

The Mac program reads the command and hands it to the same program built for Linux, which is the first process of a small virtual machine. Commands, their input and output, and signals go over serial lines, as in a sandbox. Directories are shared with 9p. When a container publishes a port, the machine asks the Mac side to open it.

A sandbox is a second QEMU beside that machine, started by the Mac program itself, with the proxy next to it. macOS's `sandbox-exec` takes the place of the container around it. [On a Mac](mac.md) says what this means for you.

## Where things are

Bloodman's directory is `/var/lib/bloodman` for root, `~/.local/share/bloodman` for any other user, and `~/.bloodman` on a Mac.

| Path in it | Holds |
| --- | --- |
| `images/` | One file for each image name |
| `layers/` | Unpacked layers, shared by images |
| `configs/`, `blobs/` | What images say about themselves, and where each layer came from, for `push` |
| `cache/`, `cache-mounts/` | The steps of builds that were done, and directories of `RUN --mount=type=cache` |
| `logins.json` | Logins to registries, for its owner only |
| `disks/` | Images turned into disks for sandboxes |
| `containers/ID/` | The settings, log and changed files of each container. For sandboxes also `allow` and `proxy.log`. |
| `volumes/` | Named volumes |
| `machine/` | On a Mac, the virtual machine for containers, its settings and its log. Images, layers and volumes are on its disk. |

Only its owner can look into this directory, and root.

## The source

| Folder | Part |
| --- | --- |
| `sys` | Linux calls |
| `oci` | Reading `config.json`, and compiling the system call filter |
| `runtime` | Creating, entering and ending containers, and cgroups |
| `image` | Names, registries, logins, and packing and unpacking layers |
| `build` | Reading Dockerfiles, copying files, and the steps of a build |
| `engine` | The commands people use, the keeper and the network |
| `sandbox` | The virtual machine, its disk, its first process and the proxy |
| `mac` | The machine for containers on a Mac, and sandboxes there |

## Work on it

```bash
blood check --all-errors
blood test
sudo bash e2e/engine.sh out/bloodman
sudo bash e2e/build.sh out/bloodman    # beside Docker, whose images it compares with
sudo bash e2e/docker.sh out/bloodman   # also podman.sh, containerd.sh and systemd.sh
sudo KERNEL=/boot/vmlinuz-... bash e2e/sandbox.sh out/bloodman
bash e2e/mac.sh out/bloodman-macos-arm64   # on a Mac, with bloodman-linux-arm64 beside it
```

`blood test` needs nothing but the compiler. The others start real containers and sandboxes, and download images.
