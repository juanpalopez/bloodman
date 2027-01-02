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
$ bloodman run --rm alpine echo hello
docker.io/library/alpine:latest: getting 1 of 1 layers
  192ef72f2d77 ready, 4 MB
hello
```

Use `sudo bloodman` if the script says so at its end: on some systems, [running without root](#without-root) isn't possible or needs one more step.

## On a Mac

On a Mac with Apple silicon, install it with [Homebrew](https://brew.sh), which brings QEMU along:

```bash
brew install juanpalopez/tap/bloodman
```

Containers and sandboxes both work then, without `sudo`:

```bash
bloodman run --rm alpine echo hello
```

The first command takes longer, because it sets up a small Linux machine. [On a Mac](mac.md) explains it.

## Upgrade

From version 0.2.0 on, Bloodman gets its newest release itself, on Linux and on a Mac:

```bash
bloodman upgrade
```

`bloodman upgrade --check` only says whether there is one. Bloodman never looks for new versions unless you ask.

On Linux, this downloads the install script of the new release and runs it for the folder that your program is in. The script does [what it did the first time](#what-the-linux-script-does), and asks for your password through `sudo` if it needs root. If something fails before the new program is in place, you keep the old one. With `bloodman upgrade --no-packages`, it installs no tools and leaves the AppArmor profile alone. Give this option at every upgrade if you want that, because Bloodman doesn't remember how you installed it. On a Mac, it runs `brew update` and `brew upgrade juanpalopez/tap/bloodman`.

Containers keep running during an upgrade on Linux, and use the new version when you start them again. On a Mac, the next command starts the virtual machine for containers again with the new version, unless something runs in it. Then it keeps the old version until you run `bloodman machine stop`. This ends running containers, but keeps them and their files. `bloodman start NAME` starts one again.

Older versions don't have this command. There, run the install command again on Linux, or `brew upgrade bloodman` on a Mac. If you built Bloodman yourself, build it again.

## What the Linux script does

It downloads the program for your processor, checks its SHA-256, and puts it in `/usr/local/bin`. It installs missing tools with `apt`, `dnf`, `pacman`, `zypper` or `apk`, and shows their names first. On Ubuntu 23.10 and newer, it adds a small AppArmor profile, `/etc/apparmor.d/bloodman`, because only programs with a profile may run without root there. It uses `sudo` for these steps, unless you are root. It starts no service.

[Read the script](install.sh) before you run it, if you like. These change what it does:

| Setting | Effect |
| --- | --- |
| `--sandboxes` | Also installs QEMU, `e2fsprogs` and `xz` |
| `--no-packages` | Installs only Bloodman, without tools or AppArmor profile, and names what is missing |
| `BLOODMAN_VERSION=0.1.0` | Installs that version instead of the latest |
| `BLOODMAN_INSTALL_DIR=/opt/bin` | Puts the program in another folder. On Ubuntu, only a folder that belongs to root lets it run without root. |

Settings in capitals go before `sh`, as in `curl … | BLOODMAN_VERSION=0.1.0 sh`.

The checksum catches a damaged download. To check that a file was built by this repository's release workflow, download it from the [releases](https://github.com/juanpalopez/bloodman/releases) and ask GitHub's command line tool:

```bash
gh attestation verify bloodman-linux-x86_64.tar.gz -R juanpalopez/bloodman
```

## What you need on Linux

| For | You need |
| --- | --- |
| Everything | Linux 5.12 or newer on x86-64 or ARM64, and `curl` |
| Running without root | `newuidmap`, `newgidmap`, and `pasta` for the network |
| Container networks | `ip` and `iptables` |
| Sandboxes | QEMU for your processor, `qemu-img`, `mkfs.ext4`, `xz`, and a kernel with its modules |
| Fast sandboxes | `/dev/kvm`, which means a real machine or nested virtualization |
| Building | Blood 0.0.30 and musl |

On Windows, use a Linux virtual machine. On ARM64 Linux, Bloodman has had far less testing than on x86-64.

## Without root

Bloodman runs as a normal user when these are in place. The script takes care of the first two:

- **The tools** `newuidmap`, `newgidmap` and `pasta`. Ubuntu 22.04 has no package for `pasta`, which comes from `passt`. There, use `sudo`, or `--network none` or `--network host`.
- **On Ubuntu 23.10 and newer, the AppArmor profile.** If you built Bloodman yourself, add it with `sudo install -m 644 tools/apparmor-profile /etc/apparmor.d/bloodman` and `sudo apparmor_parser -r /etc/apparmor.d/bloodman`. It names `/usr/local/bin/bloodman`, so change the path in it if your program is elsewhere. Only add it for a program and folders that nobody but root can change, because another program in its place would get the same right.
- **User IDs for your containers.** `/etc/subuid` and `/etc/subgid` each need a line with your name. Most systems write them when they create a user. If yours are missing, choose a range that no other line uses:

  ```bash
  sudo usermod --add-subuids 100000-165535 --add-subgids 100000-165535 "$USER"
  ```

Limits on memory and processors also need cgroup v2 and your own systemd session. On Debian and Ubuntu, that is the package `dbus-user-session`.

Root and each user have their own images and containers. `sudo bloodman ps` doesn't show yours.

### Sandboxes without root

A sandbox needs a kernel file that you can read, and Ubuntu keeps those in `/boot` for root only. Copy the one you want to use, and name it with `--kernel`:

```bash
sudo install -m 644 "/boot/vmlinuz-$(uname -r)" /usr/local/share/
bloodman sandbox run --kernel "/usr/local/share/vmlinuz-$(uname -r)" alpine
```

Sandboxes start much faster if you may use `/dev/kvm`. Join its group, then log out and in again:

```bash
sudo usermod -aG kvm "$USER"
```

## Build it yourself

On Linux, install musl (`sudo apt install musl-dev` on Debian or Ubuntu) and Blood, get the source, and build:

```bash
curl -fsSL https://blood-lang.org/install.sh | sh -s -- --version 0.0.30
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

Remove your containers first, so that nothing is still mounted. Then delete what Bloodman keeps, which is in `~/.local/share/bloodman` for what you ran without root:

```bash
bloodman ps -a -q | xargs -r bloodman rm -f
sudo rm -r ~/.local/share/bloodman
```

What you ran with `sudo` is in `/var/lib/bloodman`, and its state in `/run/bloodman`:

```bash
sudo bloodman ps -a -q | xargs -r sudo bloodman rm -f
sudo rm -rf /var/lib/bloodman /run/bloodman
```

> [!CAUTION]
> Both `rm` commands also delete your named volumes.

Last, delete the program and its AppArmor profile:

```bash
sudo rm -f /usr/local/bin/bloodman /etc/apparmor.d/bloodman
```
