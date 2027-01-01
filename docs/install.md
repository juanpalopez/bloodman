---
title: Install
description: "What Bloodman needs, and how to build it."
order: 10
group: Start
---

# Install

Bloodman runs on Linux on x86-64, as root. You build it from source with the Blood compiler, and the result is one static file.

## What you need

| For | You need |
| --- | --- |
| Everything | Linux 5.12 or newer on x86-64, root, and `curl` |
| Container networks | `ip` and `iptables` |
| Sandboxes | `qemu-system-x86_64`, `qemu-img`, `mkfs.ext4`, and a kernel with its modules |
| Fast sandboxes | `/dev/kvm`, which means a real machine or nested virtualization |
| Building | Blood 0.0.29 and musl |

On a Mac or on Windows, use a Linux virtual machine. ARM is partly prepared in the code, and untested.

On Debian or Ubuntu, this installs all the tools:

```bash
sudo apt install curl iproute2 iptables musl-dev
sudo apt install qemu-system-x86 qemu-utils e2fsprogs   # only for sandboxes
```

## Build it

Install Blood, get the source, and build:

```bash
curl -fsSL https://blood-lang.org/install.sh | sh -s -- --version 0.0.29
export PATH="$HOME/.blood/bin:$PATH"

git clone https://github.com/juanpalopez/bloodman
cd bloodman
blood build -o out/bloodman --target x86_64-unknown-linux-musl
sudo install -m 755 out/bloodman /usr/local/bin/bloodman
```

Keep the `--target`. Sandboxes need a static build, because the same file is the first program to run inside the virtual machine.

## Check it

```console
$ bloodman --version
bloodman version 0.1.0
$ sudo bloodman run --rm alpine echo hello
docker.io/library/alpine:latest: getting 1 of 1 layers
  192ef72f2d77 ready, 4 MB
hello
```

## A kernel for sandboxes

A sandbox boots a kernel of its own. By default Bloodman takes the newest one in `/boot` that has its modules in `/lib/modules`, so most machines have one already. If yours doesn't, as on some cloud images, install one:

```bash
sudo apt install linux-image-virtual
```

You can also point to a kernel with `--kernel FILE`. Its modules must be in `/lib/modules/VERSION`, or in `../lib/modules/VERSION` next to the file, as in an unpacked package. `VERSION` is what follows the first dash in the file's name: `vmlinuz-6.8.0-163-generic` needs `6.8.0-163-generic`.

## Remove it

Everything Bloodman keeps is in `/var/lib/bloodman`, and the state of what runs is in `/run/bloodman`. Remove your containers first, so that nothing is still mounted, then delete those two directories and the program.

```bash
sudo bloodman ps -a -q | xargs -r sudo bloodman rm -f
sudo rm -r /var/lib/bloodman /run/bloodman /usr/local/bin/bloodman
```

> [!CAUTION]
> The second command also deletes your named volumes, which are in `/var/lib/bloodman/volumes`.
