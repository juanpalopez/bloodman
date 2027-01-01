---
title: On a Mac
description: "The same commands on macOS, and what is different there."
order: 15
group: Start
---

# On a Mac

The commands are the same on a Mac with Apple silicon, without `sudo`:

```console
$ bloodman run --rm alpine uname -sm
Linux aarch64
```

Containers need Linux, so they run in a small virtual machine that Bloodman makes at the first command. Each sandbox gets a virtual machine of its own, directly on the Mac.

[Install](install.md) says how to get Bloodman. It uses QEMU from Homebrew, and Apple's hypervisor. Sandboxes need Homebrew in its usual place, `/opt/homebrew`.

## The machine for containers

You rarely need to think about it. It starts with the first command that needs it, and keeps images, containers and volumes on a disk in `~/.bloodman`.

| Command | Does |
| --- | --- |
| `bloodman machine status` | Shows whether it runs, its size, and what it sees |
| `bloodman machine start --cpus 4 --memory 6g` | Starts it with another size, which it keeps for the next time |
| `bloodman machine stop` | Ends its containers and switches it off |
| `bloodman machine shell` | Opens a shell in it |
| `bloodman machine rm --force` | Deletes it, with its images, containers and volumes. Sandboxes stay. |

A new size counts from the next start, so stop a running machine first.

After [an upgrade](install.md#upgrade) of Bloodman, the next command starts the machine again with the new version. While a container runs, it leaves the machine alone. Run `bloodman machine stop` when its containers may end.

The first start downloads Alpine Linux, checks the kernel's files against digests in Bloodman's source, and installs the rest from Alpine's signed packages.

### Your files

Containers can use directories under `/Users`, `/Volumes`, `/tmp` and `/var/folders`, by the same paths as on the Mac:

```bash
bloodman run --rm -v ~/my-project:/app -w /app node:22 npm test
```

Files made there belong to you. To let the machine see less, name the directories:

```bash
bloodman machine stop
bloodman machine start --share ~/code
```

Shared directories are slower than the machine's own disk. Keep databases and `node_modules` in a named volume, as in `-v modules:/app/node_modules`.

### Your network

Published ports answer on the Mac, as in `-p 8080:80` and `http://localhost:8080`. A container reaches a program on the Mac at `host.docker.internal`.

## Sandboxes

[Sandboxes](sandboxes.md) work as on Linux, with the same lists of hosts, keys and protection of Git data. What differs is the wall around QEMU. On Linux that is a container. On a Mac it is macOS's own sandbox, `sandbox-exec`, with rules that let QEMU read its own files, use the workspace, and change nothing in the project's Git data.

The machine for containers is only needed once for each image, to turn it into a disk. You can stop it while sandboxes run.

## Images for Intel processors

Most images are also made for ARM, and Bloodman takes that one. An image that is only made for Intel and AMD processors runs too, and Bloodman says so. To choose it yourself, use `--platform`:

```console
$ bloodman run --rm --platform linux/amd64 alpine uname -m
x86_64
```

The first time, Bloodman installs QEMU's emulator from Alpine's packages in the machine for containers. It doesn't use Apple's Rosetta. Emulated programs are much slower: heavy computing took ten times as long in a test on an M2 Pro. So choose ARM images where there are any. [Images for another processor](containers.md#images-for-another-processor) has the details.

Sandboxes run only ARM images.

## What is different from Linux

- **Images for Intel processors** (`linux/amd64`) run in an emulator, and only as containers. See [below](#images-for-intel-processors).
- **`chown` has no effect in a shared directory.** Use a named volume for programs that insist on it, such as databases.
- **`--network host`** is the network of the virtual machine, not of the Mac.
- **`--device`**, `bloodman oci` and the use [under Docker](docker.md) are for Linux.
- **Logins to registries** are kept on the Mac, in `~/.bloodman/logins.json`, and go to the virtual machine with the commands that pull, push or build. Docker Desktop keeps its own in the keychain, which Bloodman doesn't read.
- **`bloodman build`** needs a directory that the virtual machine [can see](#your-files).
- **Secrets on the command line** can be read by other users of the Mac while the command runs, as in `-e TOKEN=value`. Set the variable first and write `-e TOKEN`, which passes its value on without showing it.
- **File change events** don't cross from the Mac into a container. Tools that watch files need to look for changes themselves, which many call polling.

Macs with Intel processors are not supported.

## Remove it

```bash
bloodman machine rm --force
rm -rf ~/.bloodman
```
