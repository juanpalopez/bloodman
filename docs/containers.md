---
title: Containers
description: "Run images, publish ports, keep data and look inside."
order: 20
group: Use Bloodman
---

# Containers

If you know Docker's commands, you know most of these. They work with or without root, and [Install](install.md#without-root) says what the second needs.

On Linux, without root is the better choice where it works: a program that gets out of a container then has your rights, and [not root's](security.md#without-root). Root and each user have their own images and containers, and don't see each other's. So stay with one way, and if you choose root, put `sudo` before every command here.

## Run a service

This starts nginx in the background and opens it on port 8080 of your machine:

```console
$ bloodman run -d --name web -p 8080:80 nginx
393a48157f066c241dba6caa6878892bbf1502502e939767beda18584ce0f719
$ curl -s localhost:8080 | head -4
<!DOCTYPE html>
<html>
<head>
<title>Welcome to nginx!</title>
```

See what runs, read its output, and run a command in it:

```console
$ bloodman ps
ID            IMAGE                                 COMMAND                   STATUS        KIND       PORTS                 NAME
393a48157f06  nginx:latest                          /docker-entrypoint.sh ng  running       container  8080:80               web
$ bloodman logs -f web
$ bloodman exec -it web sh
```

Stop it and remove it:

```bash
bloodman stop web
bloodman rm web
```

`rm -f` does both at once. A stopped container keeps its files, and `bloodman start web` goes on with them.

## Images for another processor

Bloodman takes the image for your own kind of processor. `--platform` asks for the other one:

```bash
bloodman run --rm --platform linux/amd64 alpine uname -m
```

There are `linux/amd64`, for Intel and AMD, and `linux/arm64`. If an image isn't made for your processor and the other kind runs on your machine, Bloodman takes that and says so.

- **An emulator runs these programs**, much slower than your own kind. On a Mac, Bloodman [installs it](mac.md#images-for-intel-processors). On Linux, install `qemu-user-static`, or `qemu-user-binfmt` on Debian 13, Ubuntu 25.04 and newer.
- **Both can be here under one name.** The name alone means the one for your processor.
- **An image you built** is only for the processor you built it for. `run --platform` with another one refuses, and doesn't look for the name in a registry, where it may be somebody else's.
- **On a Mac, `sudo` and other programs that change the user** gain no rights in such a container. Start it with `--user root` instead.
- **Some programs don't work in the emulator**, such as debuggers, and others that look closely at the system.
- **Sandboxes** run only images for your own processor.

## Work in a container

Use `-it` for a shell, and `--rm` to delete the container when you leave:

```bash
bloodman run --rm -it alpine sh
```

Any command after the image replaces the image's own. The exit code of that command becomes the exit code of `bloodman run`.

## Share files

`-v` shows a directory of your machine inside the container. Start its path with `/` or `.`, and add `:ro` to keep it from being changed:

```console
$ bloodman run --rm -v .:/work:ro -w /work alpine touch x
touch: x: Read-only file system
```

A name in place of a path, such as `cache` rather than `./cache`, makes a volume that Bloodman keeps for you, in `volumes` in [its own directory](how-it-works.md#where-things-are). It outlives the containers that use it:

```console
$ bloodman run --rm -v cache:/c alpine sh -c 'echo hi > /c/f'
$ bloodman run --rm -v cache:/c alpine cat /c/f
hi
```

## Connect to the network

| Option | The container gets |
| --- | --- |
| `--network bridge` | An address of its own in `10.213.0.0/16` and a way out to the internet. This is the default. |
| `--network none` | Only its own loopback |
| `--network host` | Your machine's network, unseparated |
| `--network NAME` | A network that you made, with names between its containers |

`-p 8080:80` opens port 80 of the container as port 8080 on every address of your machine. `-p 127.0.0.1:8080:80` opens it to programs on your machine only. Ports are TCP, and publishing needs the bridge or a network of your own. A container serves at most 1000 connections to its ports at a time, and more wait.

Without root, Linux lets you publish only ports from 1024 up. Bridge networks then need the program `pasta`, from the package `passt`. Without it, `none` and `host` still work.

Other machines reach only published ports. New connections from them to a container's own address are dropped.

In a network of your own, containers find each other by name, and containers outside don't reach them:

```bash
bloodman network create shop
bloodman run -d --name db --network shop redis:alpine
bloodman run --rm --network shop redis:alpine redis-cli -h db ping
```

Containers on the default bridge can reach each other by address. There is no lookup by name there. To find an address, look for `ip` in `bloodman inspect NAME`. To give another container a name for it, start that one with `--add-host db:10.213.0.5`.

## Set limits

```bash
bloodman run --rm --memory 512m --cpus 1.5 --pids-limit 200 alpine sh
```

`--memory` takes `k`, `m` or `g`, and leaves no swap beyond it. Without `--pids-limit` a container can have 2048 processes. Without the others it can use what the machine has.

Without root, limits need cgroup v2 and your own systemd session, which most distributions have. If they are missing, Bloodman warns you and starts the container without limits.

## Take privileges away

```bash
bloodman run --rm -u 1000 --read-only --cap-drop ALL \
  --security-opt no-new-privileges alpine id
```

Each container already starts with 14 of Linux's capabilities and a filter on system calls. These options narrow it further. `--cap-add` gives a single capability back, and `--device /dev/fuse` a single device.

> [!CAUTION]
> `--privileged` takes nearly all of these protections away and gives the container every device. Root in such a container can take over your machine.

## Use images

```console
$ bloodman pull node:22 ghcr.io/owner/tool:1.2
$ bloodman images
IMAGE                                         ID            LAYERS  SIZE
docker.io/library/alpine:latest               846446f1570e  1       4 MB
docker.io/library/node:22                     d20e0f18835b  8       390 MB
$ bloodman rmi node:22
```

A name without a registry means Docker Hub, and one without a tag means `latest`. `name@sha256:...` pins an exact image. Every download is checked against its digest.

`run` only downloads an image that isn't there yet. Use `pull` to get a newer one.

**Private registries** want a login: `bloodman login ghcr.io`. [Where logins are kept](build.md#where-logins-are-kept) also says how to use those of `docker login`.

[Build and push images](build.md) makes your own.

## Keep the options in a file

A long command is easier to keep as a file, in the words that Compose uses for a service:

```bash
bloodman run -d --file web.yaml
```

[Describe it in a file](files.md) lists what can be in it. For several containers that belong together, see [Run a Compose project](compose.md).

## Check that it works

Many images say how to find out whether their program works, and Bloodman does so. You can also give a check of your own:

```bash
bloodman run -d --name web --health-cmd 'wget -q -O /dev/null http://127.0.0.1/' --health-interval 10s nginx:alpine
```

`bloodman ps` shows `starting`, `healthy` or `unhealthy`. After three failures in a row, or `--health-retries`, a container counts as unhealthy. It goes on running, and `--restart` doesn't start it again for that. `--no-healthcheck` turns off the check of the image.

## Watch what happens

`bloodman events` prints a line when a container is made, starts, ends, or changes its health, and when images, networks and volumes come and go. `--since` adds what was before, and `--until now` stops there:

```console
$ bloodman events --since 10m --until now --filter container=web
2027-01-01T13:40:02.101Z container create 3f2a9c1be07d (image=docker.io/library/nginx:alpine, name=web)
2027-01-01T13:40:02.168Z container start 3f2a9c1be07d (image=docker.io/library/nginx:alpine, name=web)
2027-01-01T13:40:12.240Z container health 3f2a9c1be07d (health=healthy, image=docker.io/library/nginx:alpine, name=web)
```

Filters are `container`, `event`, `kind`, `image` and `label`. The actions are `create`, `start`, `die`, `stop`, `kill`, `restart`, `pause`, `unpause`, `health` and `destroy`, and `pull` and `delete` for images. `--json` prints a JSON object on each line.

No daemon is needed for this: every command writes what it did into a file, which keeps the last 4 to 8 MB.

## After a restart

Bloodman has no daemon, so nothing starts containers again when the machine reboots. When only the program ends, `--restart always` or `--restart on-failure` starts it again. After a reboot, use `bloodman start NAME` or `bloodman restart NAME`, or a systemd unit that runs `bloodman run` in the foreground.
