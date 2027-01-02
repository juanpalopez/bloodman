---
title: Troubleshooting
description: "What messages mean, and what to do."
order: 80
group: Use Bloodman
---

# Troubleshooting

Find the message you got. `bloodman logs NAME` shows what a container or a sandbox printed.

## Any command

### `without root, containers need ...`

Something that running without root depends on is missing, and the message names it: a package, or numbers for your user in `/etc/subuid` and `/etc/subgid`. Add it, or use `sudo`. What changes [without root](security.md#without-root) is on the page on security.

### My images or containers are gone

Root and each user have their own. What you made with `sudo`, only `sudo bloodman ps -a` shows.

### `unknown option --...`

The option doesn't exist here, or it stands after the image name. Options go before the image. [Commands](commands.md) lists them all.

## On a Mac

### `Bloodman needs QEMU on a Mac`

Install it with `brew install qemu`.

### `the file bloodman-linux-arm64 is missing`

The Mac program needs its Linux half beside it. Install both again, from the same version.

### `containers cannot see ...`

The directory is outside of what the virtual machine sees. [Your files](mac.md#your-files) shows how to share it.

### A directory given with `--share` is empty or old inside

It was deleted and made again while the virtual machine ran. Run `bloodman machine stop`, and the next command finds the new one.

### The machine does not start

`bloodman machine status` shows where its files are. The last lines of `log` in that directory say what went wrong. If the disk is damaged, `bloodman machine rm --force` makes a new one, and deletes its images, containers and volumes.

## Images

### `there is no such image, or it needs a login`

Check the name and the tag. For a private image, use [`bloodman login`](build.md#push) first.

### `there is no image for linux/amd64`

The image was only made for other processors, and none of them can be emulated here. See [Images for another processor](containers.md#images-for-another-processor).

### `this machine cannot run programs for linux/arm64`

It has no emulator for them. Install `qemu-user-static`, or `qemu-user-binfmt` on Debian 13, Ubuntu 25.04 and newer.

### `download: curl: ...`

`curl` could not reach the registry. If your machine needs a proxy, set `HTTPS_PROXY`. With `sudo`, use `sudo -E`.

## Containers

### `exec: "...": executable file not found in $PATH`

The image doesn't have that program. Small images often have `sh` but not `bash`.

### `there is a container ... already`

The name is taken, maybe by a stopped container. See `bloodman ps -a`, then remove it with `bloodman rm NAME`.

### `..., which should show as ..., does not exist`

The directory you gave to `-v` is not there. Bloodman doesn't create it.

### A shared directory is empty inside

Without a `/` or `.` in front, `-v src:/app` means a volume called `src`, which starts empty. Write `-v ./src:/app`.

### `listen on port ...`

Something else uses that port. Choose another, as in `-p 8081:80`.

### No internet inside

Bloodman adds its `iptables` rules when a container starts. If a firewall was reloaded since, restart the container.

## Sandboxes

### `sandboxes need ...; install the packages for QEMU, qemu-utils and e2fsprogs`

See [what you need](install.md#what-you-need-on-linux).

### `no kernel for sandboxes in /boot` or `the modules of the kernel ... are not in ...`

See [a kernel for sandboxes](install.md#a-kernel-for-sandboxes).

### `this machine has no /dev/kvm, so the sandbox runs on a slow emulated processor`

It works, slowly. Use a real machine, or turn on nested virtualization for your virtual machine.

### `the processor gave up on the virtual machine (KVM: entry failed, hardware error ...)`

Bloodman starts the sandbox again, up to two times. We have seen this on some Intel cloud machines with nested virtualization, where it seems to be a fault of the Linux kernel. If all three starts fail, try a newer kernel or another type of machine.

### `--key ... takes its key from ..., which is not set here`

Export the variable. With `sudo`, use `sudo -E`. This is also needed for `bloodman start`.

### `careful: the sandbox made ....git`

The sandbox made a new Git repository in your project. Look at its `config` and `hooks` before you use Git there, or delete it.

### `... is a link, so the sandbox could change Git's data through it`

A `.git` in your project is a symbolic link, which Bloodman can't protect. Share the directory it leads to, or accept the risk with `--share-git`.

### `... is a bare Git repository`

The directory you share is itself Git's data, so the sandbox could change Git's settings in it. Share a directory with a normal checkout, or give `--share-git` if you trust the program.

### `403 Forbidden`, or `... is not on this sandbox's allowlist`

Open the host with `bloodman sandbox allow NAME HOST`. `bloodman sandbox log NAME` shows which one was refused.

### `501 Not Implemented`

The program asks the proxy to do HTTPS for it, as the small `wget` in Alpine does. Use `curl`.

### `... points into a private network, which a sandbox may reach only by its address`

Allow the IP address instead of the name, and use the address in the program.

### A program has no network, and the log shows nothing

It ignores the proxy variables. Look for a proxy setting of its own, and give it `http://bloodman.internal:3128`.

### `certificate verification failed`

Your own network replaces certificates, as some company proxies do. Put the company's certificate in the workspace and tell the program about it, for example with `-e NODE_EXTRA_CA_CERTS=FILE` or `-e GIT_SSL_CAINFO=FILE`.

### `the sandbox has no free line`

Twelve commands run in it already. End one of them.
