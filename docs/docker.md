---
title: Use it under Docker
description: "Bloodman in the place of runc, for Docker, Podman and containerd."
order: 50
group: Use Bloodman
---

# Use it under Docker

Docker hands the work of starting a container to a smaller program, which is normally `runc`. Bloodman can take that place. You keep Docker's commands, images and networks, and Bloodman creates the containers.

## Set it up

Bloodman takes `runc`'s command line when it is called `bloodman-runc`, so give it a link with that name:

```bash
sudo ln -s /usr/local/bin/bloodman /usr/local/bin/bloodman-runc
```

Add it to `/etc/docker/daemon.json`. If the file has other settings, keep them:

```json
{
  "runtimes": {
    "bloodman": { "path": "/usr/local/bin/bloodman-runc" }
  }
}
```

Restart Docker:

```bash
sudo systemctl restart docker
```

> [!CAUTION]
> Restarting Docker stops your running containers, unless you have set up live restore.

## Use it

Choose it for one container:

```bash
docker run --rm --runtime bloodman alpine echo hello
```

To use it for all of them, add `"default-runtime": "bloodman"` to the same file.

To go back, leave out `--runtime`, or remove the two settings and restart Docker.

## What to know

- Bloodman has no systemd cgroup driver. If `docker info` says `Cgroup Driver: systemd`, add `"exec-opts": ["native.cgroupdriver=cgroupfs"]` to `daemon.json`.
- `bloodman ps` does not list these containers. They are Docker's, so use `docker ps`.
- Sandboxes are not available through Docker. Use `bloodman sandbox`.
- User namespaces and hooks are written but untested.

## Podman and containerd

Both can use `bloodman-runc` too. For one container under Podman:

```bash
sudo podman --cgroup-manager cgroupfs --runtime /usr/local/bin/bloodman-runc run --rm docker.io/library/alpine echo hello
```

We ran our tests with Bloodman in the place of `runc` under all three, on one machine with cgroup v1. [How it compares](compare.md#in-the-place-of-runc) has the results. The scripts are in the source, so you can run them on your own: `e2e/docker.sh`, `e2e/podman.sh` and `e2e/containerd.sh`.
