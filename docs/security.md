---
title: Security and limits
description: "What is meant to hold, and what is missing or untested."
order: 100
group: Know it
---

# Security and limits

> [!WARNING]
> This code is new and has had no security review. Don't rely on it yet to hold hostile programs.

## What is meant to hold

**A container** shares your kernel. It has its own view of processes, files and network, 14 capabilities, a filter on system calls, and no access to devices beyond the usual harmless ones. Root inside is root outside, held back only by those limits.

**A sandbox** has its own kernel. To reach your machine, a program would have to break out of QEMU, and then out of the container around it, where it has no network, no capabilities and only the user ID of whoever owns the shared directory. That is root if root owns it, or if nothing is shared.

**On a Mac** the container around QEMU is replaced by rules of macOS's `sandbox-exec`. QEMU runs as you, and can read its own files, the image and the workspace. It can also connect to ports on the Mac itself, which a container would not let it do. Containers share the kernel of one virtual machine, and that machine can read and change the directories it is given, by default all of `/Users`. [On a Mac](mac.md#your-files) shows how to give it less.

## What a sandbox doesn't protect

- **The shared directory.** [Your Git data is protected](sandboxes.md#your-git-data-is-protected), but the program can change everything else in it, including scripts you may run later. Look at the changes first, or share it with `:ro`.
- **What it can read, it can send.** Any allowed host can receive it.
- **A host is a name.** The proxy trusts the name a program asks for, and doesn't look inside encrypted traffic. Through an allowed host that serves many sites, such as a CDN, a program may reach others.
- **Logins made inside.** Only `--key` keeps a secret out.
- **Use of the key.** The program can't read a key given with `--key`, but it can send any request to that API with it.

## What is missing

| Area | Not there yet |
| --- | --- |
| Commands | `build`, `push`, `load`, `login`, `cp`, compose, restart policies |
| Network | UDP ports, IPv6, lookup of containers by name, published ports for sandboxes |
| Platforms | There is no version for Windows or for Macs with Intel processors. ARM was only tested in the virtual machines on a Mac. |
| Rights | Running without root |
| Images | Layers packed with zstd, and file names that are not UTF-8 |
| Runtime | The systemd cgroup driver, SELinux labels for mounts, ID-mapped mounts, 32-bit system calls |

## What is untested

- Sandboxes with `/dev/kvm`. So far they ran on an emulated processor.
- OCI hooks, which have nothing to do with Git's, and user namespaces.
- cgroup v2 on a host. It was only used inside a sandbox.
- Podman with crun, its usual runtime, and a real Kubernetes cluster.
- A full agent session with a real API key.

## Report a problem

Until there is a security contact, don't put the details of a hole in a public issue. Ask the owner of the repository for a private way to send them.
