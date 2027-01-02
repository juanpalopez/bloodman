# Changelog

What changed for people who use Bloodman. The notes of a release are its part of this file.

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
