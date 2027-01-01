---
title: Let an agent use Bloodman
description: "Sandboxes as tools for an agent on your machine, within limits that you set."
order: 45
group: Use Bloodman
---

# Let an agent use Bloodman

[Run an AI agent](agents.md) puts the agent itself in a sandbox. This page is for an agent that runs on your machine, such as Claude Code in your terminal, and should start sandboxes for its own work: to run code it doesn't trust, to install things, or to test on another system.

`bloodman mcp` gives it that as tools, over the [Model Context Protocol](https://modelcontextprotocol.io). You set the limits when you start it, and the agent can't change them.

## Set it up

On Linux, let the agent start Bloodman as root, through one `sudo` rule. The rule is what holds the agent to your limits, as [Without root](#without-root) explains. An agent can't type your password, so allow exactly one command without it. Run `sudo visudo -f /etc/sudoers.d/bloodman-agent` and write this line, with your own name and project:

```text
ana ALL=(root) NOPASSWD: /usr/local/bin/bloodman mcp --workspace /home/ana/my-project --allow dev
```

Then give Claude Code the same command, word for word:

```bash
claude mcp add bloodman -- sudo -n /usr/local/bin/bloodman mcp --workspace /home/ana/my-project --allow dev
```

On a Mac there is no root and no `sudo` rule, so the command is enough:

```bash
claude mcp add bloodman -- bloodman mcp --workspace ~/my-project --allow dev
```

There, the limits hold for these tools only. An agent that can also run commands as you can start `bloodman` itself with other ones, so let your agent's program ask you before it does.

Any other program that speaks the protocol works the same way: it starts that command and talks to its input and output.

> [!CAUTION]
> Don't allow `bloodman` as a whole without a password. Whoever can run any Bloodman command as root can share your whole disk with a container, and so has root on your machine.

## What the agent can do

| Tool | What it does |
| --- | --- |
| `sandbox_start` | Make a sandbox from an image, or go on with a stopped one |
| `sandbox_exec` | Run a command in it, with a time limit. It answers the exit code, both outputs, and the hosts that were refused. |
| `sandbox_list` | List its sandboxes |
| `sandbox_remove` | Delete one |

The answers are text, and all but those of `sandbox_exec` come as `structuredContent` too. A failure has the fields `error`, `message` and `state`, with the sandboxes that there are. Its words are those of [the command line](commands.md#failures), and `sandbox_not_found`, `image_not_allowed`, `limit_reached` and `disk_full`.

The sandboxes are [the same as yours](sandboxes.md), with your Git data protected. They stop when the last session that uses them ends, and keep their files for the next one. If a sandbox left Git data behind that could run commands on your machine, the next session's agent is told to warn you, and so are you by `bloodman start`, `stop` and `rm`.

## What only you can do

| Limit | Set with | By default |
| --- | --- | --- |
| The directory they share | `--workspace DIR`, `DIR:ro` or `none` | None: you have to say |
| The hosts they reach | `--allow`, as for `sandbox run` | No host |
| The images | `--image NAME`, or the start of one, as in `--image 'ghcr.io/me/*'`. `*` alone means all of Docker Hub that is public. | Any public image of Docker Hub |
| How many there may be | `--max N` | 4 |
| Memory and processors of each | `--memory`, `--cpus` | As for `sandbox run` |

The agent reaches only the sandboxes that were made under the same limits. It can't see your containers or other sandboxes. If you change a limit, it starts with none, and `sudo bloodman ps -a` still shows you the old ones.

Images that you built, tagged or pulled with a login are left out until you name them with `--image`, because they may hold something private. A pattern such as `--image 'docker.io/library/*'` names them too: an image that you build as `mine` is called `docker.io/library/mine`.

Through `sudo`, the directory has to belong to you, so that nobody can use the rule to get at files of others. Your extra groups don't count: a directory that you reach only through one of them is refused.

When the agent needs another host, it is told to ask you. Open it for one sandbox while it runs:

```bash
sudo bloodman sandbox allow NAME docs.example.net
```

### Without root

On Linux, `bloodman mcp` also runs [without root](security.md#without-root), and then needs no `sudo` rule. But an agent that runs as you and has a shell of its own can call `bloodman` directly, and so get around every limit in the table. The limits hold only for an agent that reaches your machine through `bloodman mcp` alone. With the `sudo` rule, `sudo` is what makes them hold.

## If the agent uses the command line

An agent that may run `bloodman` itself, for example as root in a virtual machine of its own, can do everything you can. Nothing holds it to a sandbox's limits but what you tell it. These help it to work well:

- `bloodman guide` prints an overview for agents, and has this documentation as topics: `bloodman guide sandboxes`, or only a part of one with `bloodman guide commands run`. It always fits the version that is installed, and needs no network.
- `bloodman --json COMMAND` prints answers and [failures](commands.md#failures) as JSON. A failure has a word for its kind, the state that was found and the commands that help. Without `--json`, the same stands below the message as text.
- `bloodman skill` prints a skill file with what to use, what to leave out, and what to ask you first. For Claude Code, save it in your project:

  ```bash
  mkdir -p .claude/skills/bloodman
  bloodman skill > .claude/skills/bloodman/SKILL.md
  ```

- On a Mac, `ps` and `images` start [the machine for containers](mac.md#the-machine-for-containers) first if it isn't running.
- No command asks a question, and [exit codes](commands.md#exit-codes) tell a failure of Bloodman from one of the program.
