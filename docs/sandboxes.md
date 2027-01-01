---
title: Sandboxes
description: "A virtual machine for one project, with a list of hosts it may reach."
order: 30
group: Use Bloodman
---

# Sandboxes

A sandbox is an image in a virtual machine of its own. It is made for programs such as AI agents, which choose for themselves what to install and run. The program can do anything it likes inside, and sees two things of yours: one directory, and the hosts you allow.

![A sandbox reaches allowed hosts through a proxy that adds the API key, and is refused everything else](images/sandbox.svg)

## Start one

Sandboxes need a few more tools than containers. [Install](install.md) lists them. On Linux, sandboxes work with or without root, as [containers](containers.md) do. Without root:

- **The kernel has to be a file you can read.** Ubuntu, for one, keeps its kernels for root only. [Make a copy](install.md#sandboxes-without-root), and add `--kernel FILE` to the commands below that start with `bloodman sandbox run`.
- **You should be in the group [`kvm`](install.md#sandboxes-without-root).** Otherwise the sandbox runs on an emulated processor, which is slow.
- **You can share only directories that belong to you.**

Go to the project you want to share, and start a shell:

```bash
cd ~/my-project
bloodman sandbox run -it --name work --allow dev node:22 bash
```

You are root in a fresh Linux machine, in a directory with the same path as on yours. Files you write there appear on your machine at once, and belong to the owner of the directory.

When the command ends, the sandbox stops and keeps its files. Go on with it later, or delete it:

```bash
bloodman start work
bloodman exec -it work bash
bloodman rm -f work
```

`ps`, `logs`, `exec`, `stop`, `start`, `rm` and `inspect` work for sandboxes as they do for containers. Use `-d` to start one and leave it running, and `--rm` to delete it when its command ends.

## Choose what it can reach

A new sandbox reaches nothing. Each `--allow` opens one thing:

| You write | It may reach |
| --- | --- |
| `--allow example.com` | That host, on ports 443 and 80 |
| `--allow example.com:8443` | That host, on that port only |
| `--allow '*.example.com'` | Every host below `example.com`, but not `example.com` itself |
| `--allow dev` | GitHub, and the registries of npm, Yarn, PyPI, crates.io, Go, RubyGems, Debian, Ubuntu and Alpine |

You can open more while the sandbox runs, with no restart:

```bash
bloodman sandbox allow work docs.example.net
```

The log shows every attempt, so you can see what a program wanted and didn't get:

```console
$ bloodman sandbox log work
2027-01-01T02:53:09.858088101Z deny example.org:80
2027-01-01T02:53:10.161756781Z deny cdn.alpinelinux.org:443
```

There is no command to take a host away again. To do that, remove the sandbox and start a new one.

### Programs must use the proxy

The only way out is a proxy on your machine, and Bloodman sets `HTTP_PROXY` and `HTTPS_PROXY` inside to point to it. curl, git, pip and npm follow those variables. A program that ignores them has no network at all, and the small `wget` in Alpine and BusyBox fails on `https` addresses. Use `curl` instead.

Names that lead to your machine or your local network are refused, even when they are on the list. To let a sandbox reach something there, allow its IP address: `--allow 192.168.1.20:8080`.

## Keep API keys outside

With `--key`, a program can use an API without ever holding its key:

```bash
export ANTHROPIC_API_KEY=...
bloodman sandbox run -it --name work --allow dev --key anthropic node:22 bash
```

Inside, the program finds a placeholder and an address on the proxy:

```console
$ env | grep ANTHROPIC
ANTHROPIC_BASE_URL=http://bloodman.internal:3128/anthropic
ANTHROPIC_API_KEY=kept-outside-the-sandbox
```

It sends its requests to that address, and the proxy adds the real key and passes them on. The API's host does not need an `--allow`.

| You write | Key is read from | Goes to |
| --- | --- | --- |
| `--key anthropic` | `ANTHROPIC_API_KEY` | `api.anthropic.com` |
| `--key openai` | `OPENAI_API_KEY` | `api.openai.com` |
| `--key NAME=HOST,HEADER,VARIABLE` | `VARIABLE` | `HOST`, with the key in `HEADER` |

For another API, name the three parts. An API that wants `Authorization: Bearer ...` is written like this:

```bash
export ACME_KEY=...
bloodman sandbox run -it --key "acme=api.acme.dev,Authorization: Bearer,ACME_KEY" alpine sh
```

The program inside then uses `ACME_BASE_URL`.

Bloodman saves the name of the variable and never the key, so the variable must be set again when you `start` the sandbox. If you use `sudo`, write `sudo -E`, or `sudo` drops it.

## Choose what it shares

| Option | The sandbox sees |
| --- | --- |
| none | The current directory, and can change it |
| `--workspace DIR` | `DIR` instead |
| `--workspace DIR:ro` | `DIR`, without being able to change it |
| `--workspace none` | Nothing of yours |
| `--share-git` | The project's `.git` too, and can change it. See below. |

System directories such as `/`, `/etc` and `/usr` can't be shared as a whole.

### Your Git data is protected

Git runs hooks, and commands named in its settings, even for `git status`. A program that could change them could run commands on your machine. So the project's `.git` is read-only for the sandbox, also when it has another name or is a bare repository, and so are the hook directories, included settings and submodules that it names inside the project.

Git still works inside. What it changes, such as new commits, goes to the sandbox's own disk and stays there when the sandbox stops. [Run an AI agent](agents.md#when-it-is-done) shows how to get the commits out.

`--share-git` turns the protection off. Use it only for programs you trust.

> [!CAUTION]
> Everything else in the directory can be changed, and runs with your rights if you run it later. Look at scripts, Makefiles, package files and editor settings before you use them.

Two cases are only reported, not prevented:

- **The sandbox makes a new Git repository in the project.** When it stops, Bloodman names it. Don't use Git there before you have looked at its `.git/config` and `.git/hooks`.
- **Your settings name a hook directory that doesn't exist.** Bloodman warns at the start, because the sandbox could create it. On a Mac this is prevented too.

## Keep the settings in a file

`bloodman sandbox run --file agent.yaml` reads the image, the command, the directory to share and the allowed hosts from a file. See [Describe it in a file](files.md#sandboxes).

## Size it

`--memory` is half of your machine's memory by default, and at most 4 GB. `--cpus` is all of them, and at most 4. The disk can grow to 64 GB and takes only the space it uses.

A sandbox takes the time from your machine, and puts its clock right within a few seconds after a laptop slept. A time that you set inside doesn't last.

Reading and writing many small files is slower in the shared directory than on the sandbox's own disk. Keep caches and build output outside the shared directory where you can.
