---
title: Run a Compose project
description: "Start several containers that belong together from a Compose file, with names between them."
order: 37
group: Use Bloodman
---

# Run a Compose project

`bloodman compose` starts the services of a [Compose file](https://docs.docker.com/reference/compose-file/), each in containers of its own, and ends them together. Most files made for Docker Compose work as they are.

```yaml
# compose.yaml
services:
  site:
    image: wordpress
    ports: ["8080:80"]
    environment: {WORDPRESS_DB_HOST: db, WORDPRESS_DB_USER: wp, WORDPRESS_DB_PASSWORD: "${PASSWORD}", WORDPRESS_DB_NAME: wp}
    depends_on:
      db: {condition: service_healthy}
  db:
    image: mariadb:11
    environment: {MARIADB_RANDOM_ROOT_PASSWORD: 1, MARIADB_DATABASE: wp, MARIADB_USER: wp, MARIADB_PASSWORD: "${PASSWORD}"}
    volumes: ["db:/var/lib/mysql"]
    healthcheck: {test: [CMD, healthcheck.sh, --connect, --innodb_initialized], interval: 2s, retries: 30}
volumes:
  db:
```

```bash
echo PASSWORD=change-me > .env
sudo bloodman compose up -d
sudo bloodman compose ps
sudo bloodman compose logs -f site
sudo bloodman compose down
```

`up` without `-d` stays and shows what the containers print. Ctrl-C ends them, and a second Ctrl-C ends them at once. `up` again makes only those containers anew whose settings or image have changed. `down` keeps the volumes, unless you give `-v`.

All commands are listed under [Commands](commands.md#compose-commands).

## Names between services

Each project has a network of its own, in which a service is found under its name, such as `db` above. Containers outside that network can't reach it. With `networks:` you can divide a project further, and give a service more names with `aliases`.

Docker answers names with a server of its own. Bloodman writes them into `/etc/hosts` of each container and keeps them up to date. A program that asks a name server directly, past `/etc/hosts`, doesn't find them. nginx does so when it has a `resolver` setting.

## Files and variables

- Bloodman looks for `compose.yaml`, `compose.yml`, `docker-compose.yml` or `docker-compose.yaml` here, and then in the directories above. A `compose.override.yaml` beside it goes on top.
- `--file` names other files. With several, each goes on top of the one before.
- `.env` in the project's directory sets variables for the files. Those of your shell count more, but `sudo` removes most of them. Write `sudo NAME=value bloodman compose up`.
- `bloodman compose config` prints what it all comes to, with passwords in clear text. It needs no root.

## What a service can have

Everything in [Describe it in a file](files.md#what-can-be-in-it), and for a project also:

| Setting | What works |
| --- | --- |
| `depends_on` | With `condition`: started, healthy, or completed successfully, and `required` |
| `networks` | Several for one service, with `aliases` |
| `volumes` | Named volumes, which start with what the image has there, directories, and volumes without a name |
| `secrets`, `configs` | From a `file:`. They are mounted read-only and keep the file's owner and mode. |
| `profiles`, `extends`, `scale`, `deploy.replicas`, `pull_policy` | As in Docker Compose |
| `logging` | Left out, with a note. Bloodman keeps the output in its own log. |

A service can't yet have `build`, UDP ports, fixed addresses, `shm_size`, `sysctls`, or the network of another container. At the top of a file, `include`, `internal` networks, IPv6 and other drivers don't work yet. Bloodman stops with a message when a file asks for one of these, and never skips it in silence.

## After a reboot

Bloodman has no daemon. `restart: always` starts a container again when its program ends, but nothing does so after the machine itself was restarted. Run `bloodman compose up -d` then, for example from a systemd unit.

> [!WARNING]
> A Compose file can mount any directory and ask for all rights with `privileged`. Read a file from someone else before you start it, as you would a script.
