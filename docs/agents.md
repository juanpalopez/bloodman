# Run an AI agent

This page sets up Claude Code in a [sandbox](sandboxes.md). Any agent works the same way if it runs on Linux, follows the proxy variables, and lets you set the address of its API.

> [!NOTE]
> Tested with version 0.1.0: installing Claude Code 2.1.358 this way, starting it, and its requests reaching Anthropic's API through the proxy. That test used a made-up key, so a full session with a real key is still to be tried.

## Make a copy of the project

An agent can change everything in the directory it gets, including `.git`. A script it leaves in `.git/hooks`, or a command in `.git/config`, would run on your machine the next time you use Git there. So give it a copy, and keep your own:

```bash
git clone --no-hardlinks ~/my-project ~/my-project-agent
```

`--no-hardlinks` matters. Without it, both copies share files on the disk.

## Start the sandbox

From the copy:

```bash
cd ~/my-project-agent
export ANTHROPIC_API_KEY=...
sudo -E bloodman sandbox run -d --name agent --allow dev --key anthropic --memory 4g node:22
```

`--allow dev` opens GitHub and the usual package registries. `--key anthropic` lets the agent use the API while the key stays on your machine.

## Install and start the agent

```bash
sudo bloodman exec agent npm install -g @anthropic-ai/claude-code
sudo bloodman exec -it agent claude
```

The agent starts in your project. The installation stays in the sandbox, so you do this once for each one.

Don't log in with an account inside. That would put the login in the sandbox, where the agent can read it. Only `--key` keeps a secret outside.

## Watch what it reaches

```console
$ sudo bloodman sandbox log agent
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
sudo bloodman sandbox allow agent docs.example.net
```

## When it is done

Ask the agent to commit its work. Then fetch it into your own project and read it there:

```bash
cd ~/my-project
git fetch ~/my-project-agent
git diff HEAD FETCH_HEAD
git merge FETCH_HEAD
```

Fetching brings the commits, not the copy's hooks or settings. Don't run Git or anything else on your machine inside the copy, not even `git status`. Read scripts and package files in the diff with care, because they run when you build.

Keep the sandbox for next time with `bloodman stop agent`, or delete it with `bloodman rm -f agent`. Both directories stay either way.

## What can still go wrong

The sandbox limits what an agent can touch, not what it does with what it has.

- It can change or delete everything in the shared directory. With a copy, that isn't your own project.
- It can send anything it can read to any host you allow. GitHub is in `dev`, and anyone can have an account there. For secret code, allow single hosts instead of `dev`.
- It can spend money on your API key. Use a key with a spending limit.
