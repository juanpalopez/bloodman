---
title: Build and push images
description: "Make an image from a Dockerfile and send it to a registry."
order: 25
group: Use Bloodman
---

# Build and push images

Bloodman reads the Dockerfiles you have. If you run Bloodman as root on Linux, put `sudo` before every command here. Images belong to whoever builds them, so [stay with one way](containers.md).

## Build

Here is a small web server in Go, built in one image and run from another that holds nothing else:

```dockerfile
FROM golang:alpine AS build
WORKDIR /src
COPY go.mod main.go ./
RUN --mount=type=cache,target=/root/.cache CGO_ENABLED=0 go build -o /hello .

FROM scratch
COPY --from=build /hello /
EXPOSE 8080
ENTRYPOINT ["/hello"]
```

Build it in its directory, and run it:

```bash
bloodman build -t hello .
bloodman run --rm -p 8080:8080 hello
```

What the steps print goes to the error output. The image's ID alone goes to the output, so a script can use `id=$(bloodman build -q .)`.

**Steps are remembered.** A step that was done before is not done again, unless the files it copies, its arguments or a step above it changed. New times on files alone change nothing. `--no-cache` does everything again, and `bloodman builder prune` forgets it all.

**Leave files out** with a `.dockerignore`, which works as in Docker.

**A secret** for one step, such as a token to download private packages, stays out of the image:

```dockerfile
RUN --mount=type=secret,id=token,env=TOKEN ./download.sh
```

```bash
bloodman build --secret id=token,src=token.txt -t app .
```

Don't use `--build-arg` for that: its value can end up in the image.

## Push

Log in once. Bloodman asks for the password without showing it, and checks it with the registry:

```bash
bloodman login ghcr.io
```

Without a name it logs in to Docker Hub. Use an access token rather than your password where the registry offers one. In a script, pass it with `--password-stdin`.

Give the image the name it should have there, and push it:

```bash
bloodman tag hello ghcr.io/me/hello:1.0
bloodman push ghcr.io/me/hello:1.0
```

Layers that the registry already has are not sent again. `push` prints the digest at the end, with which others can pull exactly this image.

### Where logins are kept

In `logins.json` in Bloodman's data directory, `/var/lib/bloodman` or `~/.bloodman` on a Mac. Only its owner can read the file, but it is **not encrypted**, as with Docker when no keychain is set up. `bloodman logout ghcr.io` removes a login.

Logins that `docker login` saved in `~/.docker/config.json` work too, for the user Bloodman runs as. With `sudo` that is usually root, so point it at yours with `sudo DOCKER_CONFIG=$HOME/.docker bloodman push ...`. Logins in a keychain or another credential helper are not read.

## What a build may do

Each `RUN` is a container with the same limits as `bloodman run` gives it. It sees the image so far, and not your machine's files. `COPY` and `ADD` read only the directory you name, and links that lead out of it are not followed out. The same holds for the `Dockerfile` in it; one that you name with `--file` can be anywhere.

A `RUN` can reach the network, as in Docker. `--network none` turns that off. A Dockerfile can only ask for less: `RUN --network=none` always works, and `RUN --network=host` only when you build with `--network host`.

`ADD` of a web address is fetched by Bloodman itself, so from your machine's network, as Docker does. It can reach what your machine can reach, such as a server on `localhost`. With `--network none` it is refused.

[Security and limits](security.md) applies to builds as well: don't build Dockerfiles you don't trust on a machine that matters.

## What is supported

All instructions, several stages, `ARG` before `FROM`, here-documents (`RUN <<EOF`), `ADD` of downloads and of tar archives, and these options:

| Instruction | Options |
| --- | --- |
| `COPY` | `--from`, `--chown`, `--chmod` with a number, `--exclude`, `--link` |
| `ADD` | `--chown`, `--chmod` with a number, `--exclude`, `--link`, `--checksum` |
| `RUN` | `--network`, and `--mount` with the types `cache`, `bind`, `tmpfs` and `secret` |

The tests build the same Dockerfiles with Docker and compare the images file by file, with owners, permissions and times.

### For another kind of processor

`--platform linux/amd64` builds for x86-64 processors, and `--platform linux/arm64` for ARM:

```bash
bloodman build --platform linux/amd64 -t me/tool .
```

Each `RUN` then goes through an [emulator](containers.md#images-for-another-processor), which is slow for compilers. If yours can build for other processors, let it run on your own and copy the result:

```dockerfile
FROM --platform=$BUILDPLATFORM golang:alpine AS build
ARG TARGETARCH
COPY . .
RUN GOARCH=$TARGETARCH go build -o /tool .

FROM alpine
COPY --from=build /tool /tool
```

The name of an image you build belongs to the last build, whatever it was for.

### What is not

- Images for several kinds of processors at once
- Building from a Git address, and `ADD` of one
- `RUN --mount=type=ssh`, `--security` and `--device`
- `COPY --parents`, and `--chmod` in letters such as `u+x`
- Other languages than that of Dockerfiles. A `# syntax=` line is read over.
- Sharing the memory of steps between machines (`--cache-from`, `--cache-to`), attestations, and `buildx bake`
- `ADD` of archives packed with `xz`, `bzip2` or `zstd` needs that program on your machine
- Saving an image to a file, and loading it from one
