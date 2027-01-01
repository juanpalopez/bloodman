<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/brand/readme-banner-dark.svg">
  <img src="docs/brand/readme-banner-light.svg" alt="bloodman: containers and agent sandboxes, written in Blood" width="100%">
</picture>

# Bloodman

A container runtime written in [Blood](https://blood-lang.org), that also runs sandboxes for AI agents. It is one program, with no daemon and no C code of its own, in three layers:

| Layer | What it does | Compares to |
| --- | --- | --- |
| `bloodman oci` | starts a container from an OCI bundle | runc |
| `bloodman run`, `pull`, `ps` ... | images, containers, networks, logs | docker, podman |
| `bloodman sandbox` | an image in a virtual machine, with one shared directory and a list of hosts it may reach | Docker Sandboxes (`sbx`) |

## Build

With Blood 0.0.29 and musl (`apt install musl-dev`):

    blood build -o out/bloodman --target x86_64-unknown-linux-musl

Sandboxes need this static build, because the same program is the first process inside the virtual machine.

## Use

Linux and root are needed, with kernel 5.12 or newer, `curl`, `ip` and `iptables`.

    bloodman run --rm alpine echo hello
    bloodman run -d --name web -p 8080:80 nginx
    bloodman exec -it web sh
    bloodman logs -f web

`bloodman help` lists the rest. Data is in `/var/lib/bloodman`; `--data DIR` or `BLOODMAN_DATA` changes that.

### Under Docker

Docker can use the runtime in place of runc. Link the program as `bloodman-runc`, which makes it take runc's command line, and add this to `/etc/docker/daemon.json`:

    { "runtimes": { "bloodman": { "path": "/usr/local/bin/bloodman-runc" } } }

Then run `docker run --runtime bloodman alpine echo hello`.

### Sandboxes

These also need `qemu-system-x86`, `qemu-utils`, `e2fsprogs`, and a kernel with its modules (the running one by default, or `--kernel FILE`). With `/dev/kvm` they run at close to full speed; without it they work, slowly.

    export ANTHROPIC_API_KEY=...
    sudo -E bloodman sandbox run -it --name work --allow dev --key anthropic node:22 bash
    sudo bloodman sandbox log work
    sudo bloodman sandbox allow work docs.example.com

- **Its own kernel.** Each sandbox is a QEMU virtual machine. QEMU itself runs in a Bloodman container with no network, no privileges and the user ID of the workspace's owner.
- **One directory.** The workspace, by default the current directory, has the same path inside. Nothing else of the machine is shared.
- **No network but the proxy.** The virtual machine has no network card. Its only way out is a proxy on the host, which connects to allowed hosts, refuses addresses of this machine and its local networks, and logs every attempt.
- **Keys stay outside.** With `--key anthropic` the sandbox gets a base URL on the proxy and a placeholder for the key. The proxy adds the real key to requests to that API.

## Limits

General:

- Linux on x86-64 only. On a Mac it needs a Linux virtual machine. ARM is partly prepared and untested.
- There is no `build`, `load`, `push`, compose, UDP ports, IPv6, or running without root.
- Layers packed with zstd are refused, and so are file names that are not UTF-8.
- The runtime has no systemd cgroup driver, SELinux labels for mounts, or ID-mapped mounts. 32-bit system calls are refused.
- It has been tested under Docker, Podman (with cgroup v1) and containerd. Hosts with cgroup v2, ARM and a real Kubernetes cluster have not been tried. `cp` is missing.

Sandboxes:

- Programs inside must use the proxy variables (`HTTPS_PROXY`), as curl, git, pip and npm do. Others have no network.
- The proxy trusts the host name a program asks for, and does not look inside encrypted traffic. An allowed host that serves many sites, such as a CDN, may be a way to others. Any allowed host can receive what the agent can read.
- The agent can change the files in the workspace, such as scripts, Makefiles and editor settings that you may run later outside. Look at its changes first, or share the directory with `:ro`.
- Git data is protected: `.git` and what its settings point to cannot be changed from inside, unless you give `--share-git`. Commits made inside stay there; `bloodman exec NAME git bundle create - main > work.bundle` brings them out. A new repository that the agent makes in the workspace is reported when the sandbox stops, so do not use Git in there before looking at it.
- Logging in to a service inside the sandbox puts that login inside. Only `--key` keeps it out.

This code is new and has had no security review. Do not rely on it yet to hold hostile programs.

## Code

| Folder | Part |
| --- | --- |
| `sys` | Linux calls |
| `oci` | the bundle's config, and the seccomp compiler |
| `runtime` | creating, entering and ending containers, cgroups v1 and v2 |
| `image` | names, registries, unpacking layers |
| `engine` | the commands people use, and one keeper process for each container |
| `sandbox` | virtual machine, disk, first process inside, proxy |

It has no Blood packages as dependencies. `curl` does the downloads and the requests with keys, because it knows proxies and certificates and its TLS is widely reviewed. The tar reader is our own because the `tar` package drops extended attributes and refuses devices.

## Tests

    blood test
    sudo bash e2e/docker.sh out/bloodman     # the same containers under real Docker with runc and with Bloodman, compared
    sudo bash e2e/engine.sh out/bloodman
    sudo bash e2e/podman.sh out/bloodman
    sudo bash e2e/containerd.sh out/bloodman
    sudo bash e2e/compare.sh out/bloodman    # the same commands to Bloodman, Docker and Podman
    sudo bash e2e/bench.sh out/bloodman
    sudo KERNEL=/boot/vmlinuz-... bash e2e/sandbox.sh out/bloodman
