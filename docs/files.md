---
title: Describe it in a file
description: "Start a container or a sandbox from a YAML or JSON file, and print what runs as YAML."
order: 35
group: Use Bloodman
---

# Describe it in a file

`--file` takes the options of `run`, `create` and `sandbox run` from a YAML or JSON file. The file uses the words that [Compose](https://docs.docker.com/reference/compose-file/services/) has for one service.

```yaml
image: nginx:${TAG:-latest}
container_name: web
ports: ["8080:80"]
volumes: ["./site:/usr/share/nginx/html:ro"]
environment:
  LANG: C.UTF-8
mem_limit: 256m
```

```bash
bloodman run -d --file web.yaml
```

Paths in the file start from the directory the file is in. `--file -` reads the input.

## The command line comes first

Options and a command that you type go before those of the file. Options that can be given more than once, such as `-e` and `-v`, are added to the file's.

```bash
bloodman run --rm --file web.yaml --name try -m 1g nginx -t
```

When the file names an image, the words after the options are the command. Otherwise the first of them is the image.

## What can be in it

| Setting | The option it stands for |
| --- | --- |
| `image`, `command`, `entrypoint` | The image, the command, and `--entrypoint` with its arguments |
| `container_name`, `hostname`, `user`, `working_dir` | `--name`, `--hostname`, `--user`, `--workdir` |
| `environment`, `env_file`, `labels` | `--env`, `--env-file`, `--label` |
| `ports`, `volumes`, `tmpfs`, `devices` | `--publish`, `--volume`, `--tmpfs`, `--device`. The long forms of ports and volumes work too. |
| `network_mode`, `extra_hosts`, `dns` | `--network`, `--add-host`, `--dns` |
| `mem_limit`, `cpus`, `pids_limit`, `ulimits` | `--memory`, `--cpus`, `--pids-limit`, `--ulimit`. `deploy.resources.limits` works too. |
| `restart`, `healthcheck`, `stop_signal`, `stop_grace_period` | `--restart`, the `--health-...` options, `--stop-signal`, `--stop-timeout` |
| `cap_add`, `cap_drop`, `security_opt`, `privileged`, `read_only`, `init` | The options of the same names |
| `platform` | `--platform` |
| `tty`, `stdin_open` | `--tty`, `--interactive` |

Bloodman refuses a setting it doesn't know or can't do yet, so a misspelled limit doesn't pass unnoticed. Settings that start with `x-` are yours and are left alone, and so is `expose`.

A whole Compose file, with `services:`, is for [`bloodman compose`](compose.md).

## Variables

`$NAME` and `${NAME}` become the value of a variable. Write `$$` for a dollar.

| Form | Meaning |
| --- | --- |
| `${NAME:-word}` | `word` when the variable is missing or empty |
| `${NAME:?why}` | Stop with the message `why` when it is missing or empty |
| `${NAME:+word}` | `word` when it has a value, and nothing otherwise |

Without the colon, an empty variable counts as one that is there. If you use `sudo`, it removes most variables, so pass them on with `sudo NAME=value bloodman ...`. A `.env` file is read only for [projects](compose.md).

## Sandboxes

What only a sandbox has stands under `x-bloodman`:

```yaml
image: node:24-alpine
command: npm test
x-bloodman:
  workspace: .
  allow: [dev, api.example.com]
  keys: [anthropic]
```

```bash
bloodman sandbox run --file agent.yaml
```

| Setting | The option it stands for |
| --- | --- |
| `workspace` | `--workspace`. Without it, a sandbox shares the directory you are in, not the file's. |
| `allow`, `keys` | `--allow`, `--key` |
| `share_git`, `kernel` | `--share-git`, `--kernel` |

If the file is in the directory that the sandbox shares, as in the example, the sandbox can read it but not change it. Otherwise it could open more hosts for itself the next time. This holds only for a sandbox started from that file. Another one that shares the same directory can change it, so read the file again after that, or keep it elsewhere.

Of the other settings, a sandbox takes `image`, `command`, `container_name`, `environment`, `labels`, `user`, `working_dir`, `mem_limit`, `cpus`, `tty` and `stdin_open`. `bloodman run` refuses a file with `x-bloodman`, so what you meant for a sandbox never runs as an ordinary container.

> [!WARNING]
> The file decides which directory is shared, which hosts are open and which keys are used. Read a file from someone else before you start it, as you would a script.

## Print YAML

`ps`, `images`, `inspect` and `sandbox log` print YAML with `--yaml`. It says the same as [their JSON](commands.md#json). The start of an answer:

```console
$ bloodman images --yaml
---
- id: sha256:4b7ce07002c6...
  name: docker.io/library/alpine:latest
```
