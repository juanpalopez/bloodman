# How it compares

This page sets Bloodman's sandboxes beside others, as of 1 January 2027 and version 0.1.0. It says nothing about speed: so far Bloodman's virtual machines have only run on an emulated processor, so there is no fair number yet.

## The short version

Giving an agent a virtual machine with its own kernel, a closed network and hidden API keys is not unique to Bloodman. Docker Sandboxes, microsandbox and E2B also use virtual machines and can keep keys outside.

Bloodman is young. It needs root, runs only on Linux x86-64, has no snapshots, and has had no security review. If you need any of those today, choose another one.

## What we tested

The same script ran in four of them. It had one server it was allowed to reach, one it was not, a secret file outside the project, and a made-up API key.

| The agent tries to | Bloodman | gVisor | sandbox-runtime | Plain Docker |
| --- | --- | --- | --- | --- |
| Use your machine's kernel directly | Blocked | Blocked | Possible | Possible |
| Read a file outside the project | Blocked | Blocked | Possible | Blocked |
| Reach a server that is not allowed | Blocked | Possible | Blocked | Possible |
| Reach it while ignoring the proxy | Blocked | Possible | Blocked | Possible |
| See the real API key | Blocked | Possible | Blocked | Possible |
| Plant a Git hook in the project | Possible | Possible | Blocked | Possible |

How each was set up:

- **Bloodman** ran with one shared directory, one allowed host and `--key`.
- **gVisor and Docker** ran with their defaults. Neither has a list of allowed hosts of its own.
- **sandbox-runtime** ran with its optional hiding of keys turned on. Reading outside the project is its default, and can be denied.

The versions were Docker 29.10.2 with runc 1.5.3, gVisor release-20261231.0, and sandbox-runtime 0.0.84.

> [!NOTE]
> These are checks of normal behaviour, not attempts to break out. They don't show that a sandbox holds against an attacker.

Bloodman fails the last check. Until that is fixed, [give the agent a copy of your project](agents.md#make-a-copy-of-the-project).

## What others say of themselves

This comes from each project's documentation. We did not test it.

| | Isolation | Network at first | Keys outside | Runs on |
| --- | --- | --- | --- | --- |
| [Docker Sandboxes](https://docs.docker.com/ai/sandboxes/security/isolation/) | Virtual machine | You choose: open, balanced or locked down | Yes | macOS, Windows, Ubuntu |
| [microsandbox](https://github.com/superradcompany/microsandbox) | Virtual machine | Internet open, private networks closed | Yes | macOS, Windows, Linux |
| [E2B](https://github.com/e2b-dev/infra) | Virtual machine | Open, can be limited by host | Yes | Its cloud, or your Linux server |
| [Kata Containers](https://github.com/kata-containers/kata-containers) | Virtual machine | Left to the container engine | Not part of it | Linux |

There is another sandbox with a working version in Blood, [bloodbox](https://github.com/tonychang04/bloodbox). It calls itself an experiment.
