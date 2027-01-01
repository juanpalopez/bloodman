---
title: OCI runtime
description: "Start a container from a bundle, with runc's command line."
order: 60
group: Use Bloodman
---

# OCI runtime

`bloodman oci` starts a container from a bundle, which is a directory with a root file system and a `config.json`. This is the layer under `bloodman run`. You need it to build your own tools, or to look closely at one container.

It follows version 1.3.0 of the [OCI runtime specification](https://github.com/opencontainers/runtime-spec) and accepts any 1.x config.

## Run a bundle

Make a root file system, here from the files of the Alpine image, and a config to go with it:

```bash
mkdir -p demo/rootfs && cd demo
sudo bloodman run --rm -v "$PWD/rootfs:/out" alpine cp -a /bin /lib /etc /usr /out
bloodman oci spec
sudo bloodman oci run demo
```

These examples need root. Without it, use `bloodman run`, which prepares everything that a container of an ordinary user needs.

`oci spec` writes an example `config.json` that starts a shell. Leave the shell to end the container.

## Step by step

`create` readies everything and stops just before the program starts. `start` runs it. For these steps, set `"terminal": false` in `config.json` and give `args` a command that needs no terminal, such as `["/bin/date"]`.

```console
$ sudo bloodman oci create demo
$ sudo bloodman oci state demo
{
  "ociVersion": "1.3.0",
  "id": "demo",
  "status": "created",
  "pid": 23902,
  ...
}
$ sudo bloodman oci start demo
Fri Jan  1 02:57:00 UTC 2027
$ sudo bloodman oci delete demo
```

Between `create` and `start` you can set up what the container needs, such as its network. `bloodman oci` makes no network itself.

[Commands](commands.md#oci-commands) lists the rest. `bloodman oci features` prints, as JSON, what this runtime can do.
