# Heartbeat

A thousand containers on one machine have to find one heartbeat. Each is a cell of the logo. It starts at a random moment of its beat, and can reach six others and nothing else. Nobody gives the beat. After a few seconds all of them beat as one.

Then kill some: the rest beat on, and the new ones fall in.

## Run it

You need Linux, root, Python 3.10 or newer, and Bloodman with its compiler, as in [Install](../../docs/install.md). From the top of the repository:

```bash
(cd showcase/heartbeat/cell && blood build -o out/heartcell --target x86_64-unknown-linux-musl)
sudo showcase/heartbeat/heartbeat.py out/bloodman showcase/heartbeat/cell/out/heartcell --stay
```

Open http://127.0.0.1:8318 and drag over the logo. What you touch is killed, and heals from the edges inwards. Ctrl-C ends everything and leaves nothing behind.

Without `--stay` it runs by itself: start all, wait for one beat, kill a third, start them again, print the times and end. It fails when a container does not start, when one can reach more or less than it was given, or when the beat is not found again.

| Option | |
| --- | --- |
| `--count 5000` | How many, roughly: the logo has to come out even |
| `--engine run` | Start each with `run -d … alpine`, as people do, instead of from a bundle with `oci run`. Then the program may also be `docker` |
| `--network bridge` | With `--engine run`, give each a network too |
| `--result FILE`, `--record FILE` | Keep the numbers, or what there was to see |

## How it works

`cell/main.blood` is the whole program in each container. Ten times a second it tells its neighbours where it is in its beat, and moves a little towards what it heard from them. Cells differ in speed by about 5%, so they would drift apart without this. Each has up to four neighbours beside it, and the others are anywhere in the logo.

The cells have no network. Each has a directory with a socket, and sees the directories of its neighbours, because only those are mounted. So who can talk to whom is set by the container and not by the program.

`heartbeat.py` starts and kills the containers and serves the page. It hears every cell, and tells them nothing. "Beating together" is the length of the mean of all beats as arrows on a circle: near 0% when each beats for itself, 100% when all are at the same moment.

## The race with Docker

Record both, one after the other, and put them on one page:

```bash
H="sudo showcase/heartbeat/heartbeat.py"; CELL=showcase/heartbeat/cell/out/heartcell
$H docker       $CELL --engine run --record docker.json
$H out/bloodman $CELL --engine run --record bloodman.json
showcase/heartbeat/race.py Docker=docker.json Bloodman=bloodman.json >race.html
```

At the end the page compares the two recordings. If you measured more than one run, say what those gave with `--result`, and what the numbers leave out with `--note`.

Both get the same `run -d` command for each container, eight at once. Three rounds in turns on 1 January 2027, on a cloud machine with 4 processors, 16 GB and cgroup v1, with Docker 29.10.2:

| Until the last one runs | Bloodman | Docker |
| --- | --- | --- |
| 990 containers, no network | 4.8, 4.3, 4.2 s | 52.3, 48.8, 45.9 s |
| 196 containers, usual network | 2.5, 2.2, 2.2 s | 9.1, 8.0, 8.4 s |

Before you quote this:

- If your recording is from version 0.1.0, Bloodman didn't handle events and health checks then, and Docker did. Adding them [didn't change](../../docs/compare.md) how fast one container starts. Where the difference comes from is not measured.
- Without a network is the best case for Bloodman. With one, the gap is much smaller.
- This is about starting many at once. Once they run, containers of both are processes on the same kernel.
- These are containers and not [sandboxes](../../docs/sandboxes.md). A sandbox is a virtual machine, and none was measured here.

## How many?

On that machine with 4 processors, from bundles with `oci run`:

| Containers | All started after | One beat after | |
| --- | --- | --- | --- |
| 990 | 2.1 s | 4.5 s | |
| 6,457 | 25 s | 29 s | Each speaks 2.5 times a second |
| 10,010 | 130 s | not within a minute | All ran, with none failing, but the processors had too much to do |

One run each, so take them as the size of things. Cells speak less often when there are many of them for each processor, and `--tick` sets that by hand.
