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

`-p 8080:80` opens port 80 of the container as port 8080 on every address of your machine. `-p 127.0.0.1:8080:80` opens it to programs on your machine only. Ports are TCP, and publishing needs the bridge network. A container serves at most 1000 connections to its ports at a time, and more wait.

Without root, Linux lets you publish only ports from 1024 up. Bridge networks then need the program `pasta`, from the package `passt`. Without it, `none` and `host` still work.

Other machines reach only published ports. New connections from them to a container's own address are dropped.

Containers on the bridge can reach each other by address. There is no lookup by container name. To find an address, look for `ip` in `bloodman inspect NAME`. To give another container a name for it, start that one with `--add-host db:10.213.0.5`.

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
IMAGE                                         ID            LAYERS  DOWNLOAD
docker.io/library/alpine:latest               846446f1570e  1       4 MB
docker.io/library/node:22                     d20e0f18835b  8       390 MB
$ bloodman rmi node:22
```

A name without a registry means Docker Hub, and one without a tag means `latest`. `name@sha256:...` pins an exact image. Every download is checked against its digest.

`run` only downloads an image that isn't there yet. Use `pull` to get a newer one.

**Private registries.** Bloodman has no `login` command. It reads logins that `docker login` saved in `~/.docker/config.json`, for the user it runs as. With `sudo` that is usually root, so point it at yours with `sudo DOCKER_CONFIG=$HOME/.docker bloodman pull ...`. Logins kept in a credential helper are not read.

Bloodman can't build or push images yet. Build with another tool, push to a registry, and pull from there.

## After a restart

Bloodman has no daemon, so nothing restarts containers when the machine reboots or a program crashes. Use `bloodman start NAME` or `bloodman restart NAME`, or a systemd unit that runs `bloodman run` in the foreground.
