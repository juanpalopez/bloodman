---
title: Commands
description: "Every command and option."
order: 70
group: Use Bloodman
---

# Commands

Every command and option of version 0.2.0. `NAME` is a container's name, its ID, or the start of its ID.

Options go before the image or the container's name. What comes after belongs to the program inside. An option with a value is written `--name web` or `--name=web`, and short flags can be joined, as in `-it`.

## Global options

| Option | Meaning |
| --- | --- |
| `--data DIR` | Where images, containers and volumes are kept. By default `/var/lib/bloodman` for root, `~/.local/share/bloodman` for other users, and `~/.bloodman` on a Mac. |
| `--json` | Print [answers and failures as JSON](#json). `BLOODMAN_JSON=1` in the environment does the same. |
| `--version`, `-v` | Print the version |
| `--help`, `-h` | Print the list of commands |

Each data directory has its own images, containers and volumes.

## Image commands

| Command | What it does |
| --- | --- |
| `pull IMAGE ...` | Download images, or newer versions of them |
| `images [-q] [--json or --yaml]` | List the images here. `-q` prints only their IDs. |
| `rmi [-f] IMAGE ...` | Delete images. Layers that a container or the build cache still uses stay. `-f` with an ID deletes all its names. |
| `build [OPTIONS] DIR` | Make an image from the `Dockerfile` in a directory. `-` reads the Dockerfile from the input. |
| `builder prune` | Delete what builds keep to be faster, and layers that nothing uses |
| `tag IMAGE NAME` | Give an image one more name |
| `push IMAGE ...` | Send images to their registry |
| `login [-u USER] [--password-stdin] [REGISTRY]` | Check and keep a login, by default for Docker Hub |
| `logout [REGISTRY]` | Forget it |

In place of a name, `run`, `create`, `inspect`, `rmi` and `tag` take an image's ID or the start of it.

### build

[Build and push images](build.md) says which parts of Dockerfiles work.

| Option | Meaning |
| --- | --- |
| `-t`, `--tag NAME` | A name for the image. Can be given more than once. |
| `-f`, `--file FILE` | The Dockerfile. By default `Dockerfile` or `Containerfile` in the directory. |
| `--build-arg K=V` | The value of an `ARG`. `--build-arg K` alone passes on its value from your shell. |
| `--target STAGE` | Build only up to this stage |
| `--secret id=NAME,src=FILE` | A secret for `RUN --mount=type=secret`. `id=NAME,env=VARIABLE` takes it from a variable. |
| `--no-cache` | Do every step again |
| `--pull` | Look for newer versions of the images in `FROM` |
| `-q`, `--quiet` | Print only the ID, and the output of a step that fails |
| `--label K=V` | Add a label to the image |
| `--network default`, `none` or `host` | How each `RUN` is connected |
| `--add-host NAME:IP` | A name each `RUN` can look up |
| `--platform linux/amd64` or `linux/arm64` | The kind of processor to [build for](build.md#for-another-kind-of-processor) |

## run and create

`run [OPTIONS] IMAGE [COMMAND ...]` makes a container and starts it. `create` takes the same options and only makes it.

| Option | Meaning |
| --- | --- |
| `-d`, `--detach` | Run in the background and print the ID |
| `-i`, `--interactive` | Pass on what you type |
| `-t`, `--tty` | Give the program a terminal |
| `--rm` | Delete the container when it ends |
| `--name NAME` | A name to call it by |
| `-e`, `--env K=V` | Set a variable. `-e K` alone passes on its value from your shell. |
| `-v`, `--volume HERE:THERE[:ro]` | Share a directory, whose path starts with `/` or `.`, or a named volume. A new volume starts with what the image has at that place. `THERE` alone makes a volume without a name. |
| `-p`, `--publish [ADDRESS:]HOST:INSIDE[/udp]` | Open a TCP port, or a UDP port with `/udp`. With the port inside alone, Bloodman picks a free one out here, and `ps` shows it. |
| `-w`, `--workdir DIR` | The directory to start in |
| `-u`, `--user USER[:GROUP]` | The user to run as, by name or number |
| `--entrypoint PROGRAM` | Replace the image's program. `""` removes it. |
| `-h`, `--hostname NAME` | The name of the machine inside. By default the start of the ID. |
| `--network bridge`, `none`, `host` or `NAME` | How it is connected. By default `bridge`. A network of your own can be given more than once. |
| `--network-alias NAME` | Another name for it in its networks |
| `-m`, `--memory SIZE` | The most memory, such as `512m` or `2g` |
| `--cpus N` | The most processor time, such as `1.5` |
| `--pids-limit N` | The most processes. By default 2048. |
| `--cap-add C`, `--cap-drop C` | Give or take a capability, such as `NET_ADMIN` or `ALL` |
| `--read-only` | Keep the image's files from being changed |
| `--env-file FILE` | Set the variables in a file, one `K=V` on each line |
| `--tmpfs DIR[:OPTIONS]` | A directory in memory, such as `/tmp:size=64m` |
| `--add-host NAME:IP` | A name the container can look up |
| `--dns IP` | The name server to use |
| `--ulimit NAME=SOFT[:HARD]` | A limit for each process, such as `nofile=1024:4096` |
| `--device HERE[:THERE[:rwm]]` | Give it a device, such as `/dev/fuse` |
| `--privileged` | Give it all capabilities and devices, without the system call filter |
| `--init` | Put a small first process before the program, which passes on signals and clears up ended processes |
| `--restart RULE` | When to start it again: `no`, `always`, `unless-stopped`, `on-failure` or `on-failure:N`. Not after the machine was restarted. |
| `--health-cmd LINE` | A shell command that tells whether the program works, in place of the image's own check |
| `--health-interval`, `--health-timeout`, `--health-start-period`, `--health-start-interval`, `--health-retries` | When and how often to check, such as `30s` |
| `--no-healthcheck` | Don't check |
| `--stop-signal S`, `--stop-timeout SECONDS` | How `stop` asks it to end, and how long it waits |
| `-l`, `--label K=V` | A note of your own, shown by `inspect` |
| `--platform linux/amd64` or `linux/arm64` | The kind of processor the image is for. Another than yours runs in an [emulator](containers.md#images-for-another-processor). |
| `--security-opt no-new-privileges` | Keep programs from gaining rights. The only value it takes. |
| `--file FILE` | Take the image, the command and these options from a [YAML or JSON file](files.md). `-` reads the input. |

## Container commands

| Command | What it does |
| --- | --- |
| `ps [-a] [-q] [--json or --yaml]` | List what runs. `-a` adds what doesn't, `-q` prints only IDs. |
| `start [-a] NAME ...` | Start stopped containers again, in the background. `-a` stays with one and prints its output. |
| `restart [-t SECONDS] NAME ...` | Stop them and start them again |
| `stop [-t SECONDS] NAME ...` | Ask the program to end, and end it after 10 seconds or `-t` |
| `kill [-s SIGNAL] NAME ...` | Send a signal, by default `KILL` |
| `rm [-f] [-v] NAME ...` | Delete containers. `-f` stops them first, `-v` also deletes their volumes without a name. |
| `logs [-f] NAME` | Print the output so far. `-f` goes on with what follows. |
| `exec [OPTIONS] NAME COMMAND ...` | Run another command inside |
| `top NAME` | List the processes inside |
| `wait NAME ...` | Wait until they end, and print their exit codes |
| `inspect [--yaml] NAME` or `inspect [--yaml] IMAGE` | Print all that is known, as JSON or YAML |
| `pause NAME ...`, `unpause NAME ...` | Freeze the processes, and let them go on |
| `events [--since TIME] [--until TIME] [--filter KEY=VALUE] [--json]` | Print what happens to containers, sandboxes, images, networks and volumes, as it happens. See [Watch what happens](containers.md#watch-what-happens). |

`exec` takes `-i`, `-t`, `-e`, `-w` and `-u` as `run` does. For containers it also takes `-d`; for sandboxes it doesn't.

## Networks and volumes

Containers in a network of your own find each other by name, and containers outside don't reach them.

| Command | What it does |
| --- | --- |
| `network ls [-q] [--json or --yaml]` | List your networks |
| `network create NAME ...`, `network rm NAME ...` | Make them, and delete those that no container uses |
| `volume ls [-q] [--json or --yaml]` | List the volumes, and who uses them |
| `volume create NAME ...`, `volume rm NAME ...` | Make them, and delete those that no container uses, with all in them |

## Compose commands

[Run a Compose project](compose.md) explains them. Options of `compose` itself go before its command: `bloodman compose -p shop ps`.

| Option of `compose` | Meaning |
| --- | --- |
| `-f`, `--file FILE` | The Compose file. Can be given more than once. |
| `-p`, `--project-name NAME` | The project's name. By default that in the file, or the directory's. |
| `--profile NAME` | Take in the services with this profile too |
| `--env-file FILE`, `--project-directory DIR` | The variables in place of `.env`, and where relative paths start |

| Command | What it does |
| --- | --- |
| `up [-d] [SERVICE ...]` | Make and start what is missing or has changed. Also takes `--wait`, `--wait-timeout`, `--scale SERVICE=N`, `--build`, `--no-build`, `--force-recreate`, `--no-recreate`, `--no-deps`, `--no-start`, `--pull always`, `missing` or `never`, `--remove-orphans`, `-t`, `--abort-on-container-exit`, `--exit-code-from SERVICE` and `--no-log-prefix`. |
| `down [-v] [--rmi all or local] [--remove-orphans] [-t SECONDS] [SERVICE ...]` | End and delete the containers and networks, with `-v` the volumes too. `--rmi all` deletes the images, `local` only those that were built and have no name in the file. |
| `ps [-a] [-q] [--services] [--json or --yaml]` | List its containers |
| `logs [-f] [--tail N] [--no-log-prefix] [SERVICE ...]` | Print what they said |
| `exec [OPTIONS] SERVICE COMMAND ...` | Run another command in a service. `-T` goes without a terminal, `--index N` picks one of several. |
| `run [--rm] [-d] [OPTIONS] SERVICE [COMMAND ...]` | Run a command in a new container of the service, without its ports unless you give `--service-ports` |
| `create`, `start`, `stop`, `restart`, `kill`, `pause`, `unpause`, `rm`, `top` | As for containers, for all services or those you name |
| `build [--no-cache] [--pull] [-q] [--build-arg K=V] [SERVICE ...]` | Make the images of services that have `build:` |
| `push [SERVICE ...]` | Send those to their registry, if the file names them |
| `pull [SERVICE ...]` | Download the images of the others |
| `port SERVICE PORT[/udp]` | Print where a port of the service is open out here |
| `config [--json] [-q]` | Print the files put together. `--services`, `--volumes`, `--networks`, `--images` and `--profiles` list names. |
| `ls [-a] [-q] [--json or --yaml]` | List the projects on this machine |
| `version [--short]` | Print the version, which is that of Bloodman |

## Sandbox commands

| Command | What it does |
| --- | --- |
| `sandbox run [OPTIONS] IMAGE [COMMAND ...]` | Make a sandbox and run a command in it |
| `sandbox allow NAME HOST ...` | Let it reach more hosts, at once |
| `sandbox log [--json or --yaml] NAME` | What it reached, and what it was refused |
| `sandbox help` | Print this list |

| Option of `sandbox run` | Meaning |
| --- | --- |
| `--name`, `--rm`, `-d`, `-e`, `-w`, `-u`, `-l` | As for `run` |
| `-i`, `-t` | Accepted, and not needed: a sandbox uses your terminal when there is one |
| `--workspace DIR[:ro]` | The directory to share, by default the current one. `none` shares nothing. |
| `--share-git` | Let it change the project's `.git`, which is read-only otherwise |
| `--allow HOST[:PORT]` | A host it may reach, `*.example.com`, or `dev`. Can be given more than once. |
| `--key NAME` | `anthropic`, `openai`, or `NAME=HOST,HEADER,VARIABLE`. Can be given more than once. |
| `--memory SIZE` | By default half of the machine's, and at most 4 GB. At least `256m`. |
| `--cpus N` | A whole number. By default all, and at most 4. |
| `--kernel FILE` | The kernel to boot. By default the newest in `/boot` that has modules. Without root, it has to be a file you can read. |
| `--file FILE` | Take the image, the command and these options from a [YAML or JSON file](files.md#sandboxes). `-` reads the input. |

`dev` stands for these hosts:

```text
github.com  *.github.com  *.githubusercontent.com
registry.npmjs.org  registry.yarnpkg.com
pypi.org  files.pythonhosted.org
crates.io  index.crates.io  static.crates.io
proxy.golang.org  sum.golang.org  rubygems.org
deb.debian.org  security.debian.org
archive.ubuntu.com  security.ubuntu.com  ports.ubuntu.com
dl-cdn.alpinelinux.org  cdn.alpinelinux.org
```

## Commands for agents

[Let an agent use Bloodman](operate.md) explains them.

| Command | What it does |
| --- | --- |
| `mcp --workspace DIR[:ro] [OPTIONS]` | Offer sandboxes as tools, over the Model Context Protocol |
| `skill` | Print what an agent should know, as a skill file |
| `guide [TOPIC [SECTION]]` | Print this documentation, in the version that fits the program. Alone it is an overview for agents, and `guide list` has the topics. `guide commands run` prints one part of a page. |

| Option of `mcp` | Meaning |
| --- | --- |
| `--workspace DIR[:ro]` | The directory that every sandbox shares, or `none`. Has to be given. |
| `--allow`, `--key`, `--memory`, `--cpus`, `--kernel` | As for `sandbox run`, for every sandbox |
| `--image NAME` | An image the agent may use, or the start of one and a `*`. Can be given more than once. By default any image of Docker Hub. |
| `--max N` | How many sandboxes there may be. By default 4. |

### JSON

`ps`, `images` and `sandbox log` print one JSON array with `--json`. `inspect` always prints JSON, unless you ask for YAML.

With `--json` before the command, as in `bloodman --json stop web`, other commands answer so too:

| Command | Prints |
| --- | --- |
| `ps`, `images`, `events`, `network ls`, `volume ls`, `sandbox log`, `compose ps`, `compose ls`, `compose config` | The same as with `--json` after them |
| `run -d`, `create`, `start`, `stop`, `restart`, `kill`, `pause`, `unpause`, `rm`, `wait`, `sandbox run -d`, `sandbox allow` | For each container one line, an object with the fields of `ps`: how it is now. After `rm`, `status` is `removed`. |
| `pull`, `push`, `tag` | For each image one line, an object with the fields of `images` |
| `rmi`, `network create`, `network rm`, `volume create`, `volume rm` | For each one line, an object with `kind`, `name` and `status`, which is `created` or `removed` |
| `guide`, `--version` | An object with the text, or the version |

`run` without `-d`, `exec` and `logs` print what the program prints, unchanged. Commands that are not in this table print their usual text.

With `--yaml`, all four print the same facts as YAML. `inspect --yaml` prints one document for each name.

| Command | Fields of each entry |
| --- | --- |
| `ps --json` | `id`, `name`, `kind` (`container` or `sandbox`), `image`, `command`, `status` (`created`, `running`, `paused` or `exited`), `exit_code`, `ports`, `labels`, `created` |
| `images --json` | `id`, `name`, `digest`, `layers`, `size_bytes`, `pulled` |
| `sandbox log --json` | `time`, `verdict` (`allow`, `deny` or `key`), `target` |

### Failures

A failure says what happened, and where it helps, what was found and which command helps:

```text
bloodman: the container web does not run
  now:  web is exited (code 137), from docker.io/library/alpine:latest
  next: bloodman start web
  next: bloodman logs web
```

With `--json` before the command, the last line of the error output is an object. Progress and warnings may stand before it.

| Field | Meaning |
| --- | --- |
| `ok` | Always `false` |
| `error` | The kind of failure, as a word from the list below |
| `message` | The sentence |
| `command`, `exit_code` | Which command failed, and the [code](#exit-codes) it ended with |
| `state` | What was found, where that helps: the container with the fields of `ps`, the containers that there are, or `similar` words |
| `next` | Commands that help. They may be none. |
| `guide` | The command that prints the part of this page to read |

If `run` or `exec` end with a code and no such line, it is the program's own.

| `error` | Meaning |
| --- | --- |
| `bad_usage`, `unknown_command`, `unknown_option`, `unknown_topic` | The command line is wrong |
| `bad_file`, `file_not_found` | The same for a YAML file, a Compose file or a Dockerfile |
| `container_not_found`, `image_not_found`, `network_not_found`, `volume_not_found` | There is none of that name here. For an image of a registry, it may also need a login. |
| `ambiguous_name` | The start of an ID fits more than one |
| `name_taken`, `port_taken`, `in_use`, `busy` | Something else has it or uses it now |
| `not_running`, `already_running`, `still_running`, `not_a_sandbox` | The container is not in the state that the command needs |
| `program_not_found`, `program_not_runnable` | The program for the container is not in it, or can't be run |
| `program_missing`, `setup_missing` | This machine lacks something that Bloodman needs, and the message names it |
| `login_needed`, `registry_failed`, `wrong_platform` | The registry wants a login, didn't answer as it should, or has no image for this processor |
| `sandbox_failed`, `machine_failed` | The virtual machine did not start |
| `download_failed`, `upgrade_failed`, `not_upgradable` | `upgrade` could not reach the releases, could not install the new one, or this program was installed in another way |
| `failed` | Anything else: read `message` |

The words stay the same from one version to the next, and there may be new ones. `message` may change. Under `bloodman oci`, failures look as those of `runc`.

## Machine commands

Only [on a Mac](mac.md#the-machine-for-containers), for the virtual machine that containers run in.

| Command | Does |
| --- | --- |
| `bloodman machine status` | Shows its state, size and shared directories |
| `bloodman machine start [--cpus N] [--memory SIZE] [--share DIR]...` | Starts it, and keeps what you chose for the next time |
| `bloodman machine stop` | Ends its containers and switches it off |
| `bloodman machine shell [COMMAND]` | A shell or a command in it |
| `bloodman machine rm --force` | Deletes it, with its images, containers and volumes |

## Upgrade

| Command | Does |
| --- | --- |
| `bloodman upgrade` | Gets the newest release in place of this program, as [Install](install.md#upgrade) explains. Never an older version. |
| `bloodman upgrade --check` | Only says whether there is a newer one |
| `bloodman upgrade --no-packages` | On Linux, installs no missing tools and leaves the AppArmor profile alone |

With `--json` before it, `bloodman upgrade` prints an object with `version`, which is the one installed now, `latest`, and `upgraded`.

## OCI commands

Written `bloodman oci COMMAND`, or `bloodman-runc COMMAND` through a link of that name.

| Command | What it does |
| --- | --- |
| `create [--bundle DIR] [--pid-file FILE] [--console-socket PATH] ID` | Make a container, without starting its program |
| `start ID` | Start the program of a created container |
| `run [--bundle DIR] [--detach] ID` | Both at once, and delete it at the end |
| `exec [--process FILE] [--tty] [--detach] [--env K=V] [--cwd DIR] [--user UID[:GID]] ID COMMAND ...` | Run another command inside |
| `state ID` | Print its state, as JSON |
| `list [--format json] [--quiet]` | List containers |
| `kill [--all] ID [SIGNAL]` | Send a signal, by default `TERM` |
| `delete [--force] ID` | Delete a stopped container. `--force` ends it first. |
| `pause ID`, `resume ID` | Freeze the processes, and let them go on |
| `ps [--format json] ID` | List the processes inside |
| `update --resources FILE ID` | Change its limits |
| `spec [--bundle DIR]` | Write an example `config.json` |
| `features` | Print what the runtime can do, as JSON |

Before the command you can give `--root DIR` for its state (by default `/run/bloodman`), `--log FILE`, and `--log-format text` or `json`.

## Environment variables

| Variable | Used for |
| --- | --- |
| `BLOODMAN_DATA` | The data directory, when there is no `--data` |
| `DOCKER_CONFIG` | Where to find `config.json` with the logins of `docker login`. By default `~/.docker`. |
| `HTTPS_PROXY`, `NO_PROXY` | Your own proxy, if your machine needs one. Used for downloads and for what sandboxes send. |
| `ANTHROPIC_API_KEY`, `OPENAI_API_KEY` | The keys for `--key anthropic` and `--key openai` |

If you use `sudo`, it drops most variables. `sudo -E` keeps them.

## Exit codes

`run` and `exec` end with the exit code of the program inside. Bloodman adds these of its own:

| Code | Meaning |
| --- | --- |
| 1 | The command failed, or its command line was wrong |
| 125 | The same for `run` and `create` |
| 126 | The program is there but can't be run |
| 127 | The program was not found |
| 128 + N | The program was ended by signal N, such as 137 for `KILL` |
