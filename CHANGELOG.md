# Changelog

What changed for people who use Bloodman. The notes of a release are its part of this file.

## [0.2.0]

- **Compose:** `bloodman compose` starts the services of a `compose.yaml` together, with networks, health checks, restart rules, `build` and `push`.
- **YAML:** `run` and `sandbox run` take their options from a file with `--file`, and lists can be printed with `--yaml`.
- **Networks and ports:** networks with names, where containers find each other by name, and published UDP ports.
- **Events, health checks, restart rules** and commands for volumes.
- **Updates on a Mac:** the Linux machine for containers starts again with the new version by itself, unless something runs in it.
- **Images for another processor:** `--platform linux/amd64` runs and builds x86-64 images on a Mac with Apple silicon, in an emulator. On Linux it works in both directions, with the emulator from your distribution.
- **For agents:** `bloodman guide` has the documentation in the program. Failures say what was found and which command helps, and `bloodman --json` prints answers and failures as JSON.
- **Upgrades:** `bloodman upgrade` gets the newest release, on Linux and on a Mac. To come to 0.2.0 itself, run the install command again, or `brew upgrade bloodman` on a Mac.
- **Quicker commands:** `exec` in a sandbox, and every container command on a Mac, no longer waits for the next look at the line to the virtual machine.
- **Fix:** a command in a sandbox, or any container command on a Mac, could wait for ever when the machine was busy while the sandbox started.
- **Fix:** `sandbox run` and `start` waited for ever when the processor gave up on a new virtual machine, as it can on some Intel cloud machines. Now they start it again, and say so.
- **Kubernetes and Nomad:** tested as the runtime of both. See [Use it under Kubernetes and Nomad](docs/kubernetes.md).

## [0.1.3]

Fixes how input reaches a command in a sandbox, and on a Mac in any container. After a command that ended before it had read all its input, the next command could hang or get its input wrong. Bloodman now sends input only once the command has started. Please update.

## [0.1.2]

Fixes a fault on Macs: after about a thousand connections to published ports within a few seconds, the virtual machine for containers could stop for good, and only ending it by force helped. It now keeps running. In such a burst it refuses new connections and commands until old connections are gone, which takes some seconds.

On a Mac, run `bloodman machine stop` once after the update, or the fix doesn't count yet. This ends running containers, but keeps them and their files. On Linux, nothing changes but the text of one error message.

## [0.1.1]

Fixes two faults of 0.1.0 that could show while another program on the machine renames or mounts files:

- A container sometimes didn't start, and said "Resource temporarily unavailable".
- A container with a user given as a number could get the group 0 (root) inside instead of the user's own group, without a word. This only concerns images that reach `/etc/passwd` or `/etc/group` through a link with `..` in it.

Bloodman also reports an error now when it can't read these two files of an image, where it took them for missing before. An image without them starts as usual.

On a Mac, run `bloodman machine stop` once after the update. Its virtual machine keeps the old version until then. This ends running containers, but keeps them and their files.

## [0.1.0]

The first version: containers from any registry, agent sandboxes in virtual machines, and the command line of `runc`. It runs on Linux and on Macs with Apple silicon. Bloodman has had no security review and isn't ready for hostile code.
