---
title: Security and limits
description: "What is meant to hold, and what is missing or untested."
order: 100
group: Know it
---

# Security and limits

> [!WARNING]
> This code is new and has had no outside security audit. Don't rely on it yet to hold hostile programs.

## What is meant to hold

**A container** shares your kernel. It has its own view of processes, files and network, 14 capabilities, a filter on system calls, and no access to devices beyond the usual harmless ones. Root inside is root outside, held back only by those limits.

**A sandbox** has its own kernel. To reach your machine, a program would have to break out of QEMU, and then out of the container around it, where it has no network, no capabilities and only the user ID of whoever owns the shared directory. That is root if root owns it. If nothing is shared, it is a user that owns nothing.

**A step of a build** is a container like any other. A Dockerfile can't read files outside the directory it is built from, or write outside the image.

**On a Mac** the container around QEMU is replaced by rules of macOS's `sandbox-exec`. QEMU runs as you, and can read its own files, the image and the workspace. It can also connect to ports on the Mac itself, which a container would not let it do. Containers share the kernel of one virtual machine, and that machine can read and change the directories it is given, by default all of `/Users`. [On a Mac](mac.md#your-files) shows how to give it less.

## What a sandbox doesn't protect

- **The shared directory.** [Your Git data is protected](sandboxes.md#your-git-data-is-protected), but the program can change everything else in it, including scripts you may run later. Look at the changes first, or share it with `:ro`.
- **What it can read, it can send.** Any allowed host can receive it.
- **A host is a name.** The proxy trusts the name a program asks for, and doesn't look inside encrypted traffic. Through an allowed host that serves many sites, such as a CDN, a program may reach others.
- **Logins made inside.** Only `--key` keeps a secret out.
- **Use of the key.** The program can't read a key given with `--key`, but it can send the usual requests to that API with it, and you pay for them.

## Logins to registries

`bloodman login` keeps them in a file that only its owner can read, and doesn't encrypt them. They are sent only over HTTPS, except to a registry on your own machine.

## What an agent can do through `bloodman mcp`

On Linux, [it](operate.md) usually runs as root, and takes requests from an agent. The agent chooses an image, a name, and commands that run inside a sandbox. The directory, the hosts, the keys and the number of sandboxes come only from the command line that you wrote, and sandboxes made under other limits are refused.

- **Any public image of Docker Hub**, unless you name some with `--image`. Your logins are used only for images you name, and only then can the agent read what you built here. Your machine downloads and unpacks it as root.
- **Disk space.** A new sandbox needs 5 GB free, but those that run can fill the disk, up to 64 GB each. Images stay when a sandbox is removed, until you delete them with `bloodman rmi`.
- **The directory** is opened with your rights and has to belong to you, at every start.

## What is missing

| Area | Not there yet |
| --- | --- |
| Commands | `save`, `load`, `cp`, compose, restart policies |
| Network | UDP ports, IPv6, lookup of containers by name, published ports for sandboxes |
| Platforms | There is no version for Windows or for Macs with Intel processors. Sandboxes on ARM were only tested on a Mac. |
| Images | Layers packed with zstd, and file names that are not UTF-8 |
| Runtime | SELinux labels for mounts, ID-mapped mounts, 32-bit system calls |

## Without root

On Linux, Bloodman also runs as an ordinary user. Root in a container is then you outside, and the container's other users are numbers that `/etc/subuid` sets aside for you. Who breaks out of a container has your rights, which means your files, but not root's.

- **Your containers are better separated from root than from each other.** All of them share one user namespace, and so does the process that looks after each. Use a sandbox for what you don't trust.
- **A container can't reach your machine's own `127.0.0.1`.** `pasta` carries its traffic, as you.
- **Limits need cgroup v2 and your own systemd**, which most distributions have. Without them, Bloodman warns and runs the container without limits.
- **A sandbox can share only directories that belong to you.**
- **Ubuntu keeps user namespaces from ordinary programs.** The installer adds an AppArmor profile that allows them for `/usr/local/bin/bloodman`. Any user of the machine can use them through Bloodman then.

## What is untested

- OCI hooks, which have nothing to do with Git's.
- User namespaces under Docker and containerd.
- A real Kubernetes cluster. Pods were only tested through containerd.
- A full agent session with an API key. With a Claude plan it [works](agents.md#use-a-claude-plan).

## Report a problem

[Report a security hole privately](https://github.com/juanpalopez/bloodman/security/advisories/new) on GitHub, so that only the people who look after Bloodman see it until there is a fix. You need a GitHub account. Please don't put its details in a public issue.

Everything else is welcome as [an issue](https://github.com/juanpalopez/bloodman/issues).
