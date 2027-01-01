---
title: Install
description: "Install Bloodman with one command, and what it needs."
order: 10
group: Start
---

# Install

## On Linux

One command installs Bloodman and the tools it calls:

```bash
curl -fsSL https://github.com/juanpalopez/bloodman/releases/latest/download/install.sh | sh
```

If you want [sandboxes](sandboxes.md) for AI agents, this also installs QEMU and what goes with it:

```bash
curl -fsSL https://github.com/juanpalopez/bloodman/releases/latest/download/install.sh | sh -s -- --sandboxes
```

Then try it:

```console
$ sudo bloodman run --rm alpine echo hello
docker.io/library/alpine:latest: getting 1 of 1 layers
  192ef72f2d77 ready, 4 MB
hello
```

To update, run the command again.

## On a Mac

On a Mac with Apple silicon, install it with [Homebrew](https://brew.sh), which brings QEMU along:

```bash
brew install juanpalopez/tap/bloodman
```

Containers and sandboxes both work then, without `sudo`:

```bash
bloodman run --rm alpine echo hello
```

The first command takes longer, because it sets up a small Linux machine. [On a Mac](mac.md) explains it. To update, run `brew upgrade bloodman`.

## What the Linux script does

It downloads the program for your processor, checks its SHA-256, and puts it in `/usr/local/bin`. It installs missing tools with `apt`, `dnf`, `pacman`, `zypper` or `apk`, and shows their names first. It uses `sudo` for those two steps, unless you are root. It starts no service and changes no settings of its own.

[Read the script](install.sh) before you run it, if you like. These change what it does:

| Setting | Effect |
| --- | --- |
| `--sandboxes` | Also installs QEMU, `e2fsprogs` and `xz` |
| `--no-packages` | Installs only Bloodman, and names the tools that are missing |
| `BLOODMAN_VERSION=0.1.0` | Installs that version instead of the latest |
| `BLOODMAN_INSTALL_DIR=/opt/bin` | Puts the program in another folder |

Settings in capitals go before `sh`, as in `curl … | BLOODMAN_VERSION=0.1.0 sh`.

The checksum catches a damaged download. To check that a file was built by this repository's release workflow, download it from the [releases](https://github.com/juanpalopez/bloodman/releases) and ask GitHub's command line tool:

```bash
gh attestation verify bloodman-linux-x86_64.tar.gz -R juanpalopez/bloodman
```

## What you need on Linux

| For | You need |
| --- | --- |
| Everything | Linux 5.12 or newer on x86-64 or ARM64, root, and `curl` |
| Container networks | `ip` and `iptables` |
| Sandboxes | QEMU for your processor, `qemu-img`, `mkfs.ext4`, `xz`, and a kernel with its modules |
| Fast sandboxes | `/dev/kvm`, which means a real machine or nested virtualization |
| Building | Blood 0.0.29 and musl |

On Windows, use a Linux virtual machine. On ARM64 Linux, Bloodman has had far less testing than on x86-64.

## Build it yourself

On Linux, install musl (`sudo apt install musl-dev` on Debian or Ubuntu) and Blood, get the source, and build:

```bash
curl -fsSL https://blood-lang.org/install.sh | sh -s -- --version 0.0.29
export PATH="$HOME/.blood/bin:$PATH"

git clone https://github.com/juanpalopez/bloodman
cd bloodman
blood build -o out/bloodman --target x86_64-unknown-linux-musl
sudo install -m 755 out/bloodman /usr/local/bin/bloodman
```

Keep the `--target`. Sandboxes need a static build, because the same file is the first program to run inside the virtual machine. On ARM64, it is `aarch64-unknown-linux-musl`.

On a Mac you need two files in the same folder: the Mac program, and the Linux program for its virtual machines. Build the first with Xcode's command line tools:

```bash
blood build -o out/bloodman --target aarch64-apple-macosx
```

Build the second from the same source on ARM64 Linux, as above, and name it `bloodman-linux-arm64`.

## A kernel for sandboxes

A sandbox boots a kernel of its own. By default Bloodman takes the newest one in `/boot` that has its modules in `/lib/modules`, so most machines have one already. If yours doesn't, as on some cloud images, install one:

```bash
sudo apt install linux-image-virtual
```

You can also point to a kernel with `--kernel FILE`. Its modules must be in `/lib/modules/VERSION`, or in `../lib/modules/VERSION` next to the file, as in an unpacked package. `VERSION` is what follows the first dash in the file's name: `vmlinuz-6.8.0-163-generic` needs `6.8.0-163-generic`.

On Arch Linux, Bloodman takes the kernel that lies beside its modules in `/lib/modules`. On Alpine, whose kernel file is named without its version, give it a second name that Bloodman recognizes:

```bash
sudo cp /boot/vmlinuz-lts "/boot/vmlinuz-$(uname -r)"
```

## Remove it

On a Mac, [delete the machine](mac.md#remove-it) and then run `brew uninstall bloodman`. On Linux:

Everything Bloodman keeps is in `/var/lib/bloodman`, and the state of what runs is in `/run/bloodman`. Remove your containers first, so that nothing is still mounted, then delete those two directories and the program.

```bash
sudo bloodman ps -a -q | xargs -r sudo bloodman rm -f
sudo rm -r /var/lib/bloodman /run/bloodman /usr/local/bin/bloodman
```

> [!CAUTION]
> The second command also deletes your named volumes, which are in `/var/lib/bloodman/volumes`.
