---
title: Run an AI agent
description: "Claude Code or another agent in a sandbox, with its API key kept outside."
order: 40
group: Use Bloodman
---

# Run an AI agent

This page sets up Claude Code in a [sandbox](sandboxes.md). To let an agent outside start sandboxes itself, see [Let an agent use Bloodman](operate.md). Any agent works the same way if it runs on Linux, follows the proxy variables, and lets you set the address of its API.

> [!NOTE]
> Tested with version 0.1.0: installing Claude Code 2.1.358 this way, starting it, and its requests reaching Anthropic's API through the proxy. That test used a made-up key, so a full session with a real key is still to be tried.

## Start the sandbox

From the project the agent should work on. On Linux without root, you may have to add [`--kernel FILE`](sandboxes.md#start-one). With `sudo`, write `sudo -E`, so that it passes on your key.

```bash
cd ~/my-project
export ANTHROPIC_API_KEY=...
bloodman sandbox run -d --name agent --allow dev --key anthropic --memory 4g node:22
```

`--allow dev` opens GitHub and the usual package registries. `--key anthropic` lets the agent use the API while the key stays on your machine.

## Install and start the agent

```bash
bloodman exec agent npm install -g @anthropic-ai/claude-code
bloodman exec -it agent claude
```

The agent starts in your project. The installation stays in the sandbox, so you do this once for each one.

Don't log in with an account inside. That would put the login in the sandbox, where the agent can read it. Only `--key` keeps a secret outside.

## Watch what it reaches

```console
$ bloodman sandbox log agent
2027-01-01T02:55:18.93463707Z allow registry.npmjs.org:443
2027-01-01T02:56:27.342570817Z key POST api.anthropic.com/v1/messages
2027-01-01T02:56:31.603118793Z deny api.anthropic.com:443
```

| Word | Means |
| --- | --- |
| `allow` | A connection to a host on the list |
| `key` | A request that the proxy added your key to |
| `deny` | A connection that was refused |

The `deny` above is normal. Claude Code also tries its API's host directly for side requests, and works without them.

If the agent needs a site, such as documentation, open it while it runs:

```bash
bloodman sandbox allow agent docs.example.net
```

## When it is done

The agent's files are in your project already. Its commits are not, because [your Git data is protected](sandboxes.md#your-git-data-is-protected). Look at what it changed:

```bash
git status
git diff
```

Read scripts and package files with care, because they run when you build. If the sandbox's `bloodman stop` named a new repository, look at that one before you use Git in it.

Then commit the files yourself, or take the agent's own commits. For that, the sandbox must still run:

```bash
bloodman exec agent git bundle create - HEAD > /tmp/agent.bundle
git fetch /tmp/agent.bundle HEAD
git log -p HEAD..FETCH_HEAD
git reset FETCH_HEAD
```

`git reset` moves your branch to the agent's last commit and leaves the files as they are. Use it only if you made no commits of your own meanwhile. Otherwise, commit the files yourself.

Start a new sandbox for the next piece of work, so that it begins with your latest commits. Delete the old one with `bloodman rm -f agent`. Your project stays, and commits you didn't take are gone.

## What can still go wrong

The sandbox limits what an agent can touch, not what it does with what it has.

- It can change or delete every file in the project except your Git data. Commit your work first, and you can get it back.
- It can send anything it can read to any host you allow. GitHub is in `dev`, and anyone can have an account there. For secret code, allow single hosts instead of `dev`.
- It can spend money on your API key. Use a key with a spending limit.
