#!/usr/bin/env python3
"""Measures Bloodman's sandboxes beside Docker Sandboxes (sbx) and Cloudflare Computer, on one machine.

usage: bench.py --bloodman PATH [--kernel FILE] [--tools bloodman,sbx,cf-container,cf-shell] [--rounds N] [--out FILE]

Each tool gets the same commands, 2 processors and 4 GB where it lets us say so, and a project directory of its
own. The order of the tools moves on by one in each round. Times are what a person waits for the command, so they
include each tool's own command line. Every single value goes to the JSON file; the summary shows medians.

sbx must be installed and signed in (`sbx login`), with its network policy set (`sbx policy init balanced`).
The two Cloudflare tools need Node and, for cf-container, Docker. They run under `wrangler dev`, which starts a plain
Docker container and not what Cloudflare's own machines run, so they say nothing about the speed of its cloud.
"""
import argparse, concurrent.futures, json, os, pathlib, platform, shutil, statistics, subprocess, sys, tempfile, time, urllib.request

HERE = pathlib.Path(__file__).resolve().parent
FAKE_KEY = "sk-ant-fake-key-of-the-benchmark"


def sh(args, timeout=240, **more):
    return subprocess.run(args, capture_output=True, text=True, timeout=timeout, stdin=subprocess.DEVNULL, **more)


def must(args, **more):
    r = sh(args, **more)
    if r.returncode: raise RuntimeError(f"{' '.join(map(str, args))[:200]}: {(r.stderr or r.stdout)[-600:]}")
    return r.stdout


class Bloodman:
    label, project, keeps, is_vm = "Bloodman", True, True, True

    def __init__(self, o):
        self.exe, self.kernel = o.bloodman, ["--kernel", o.kernel] if o.kernel else []
        self.env = {**os.environ, "ANTHROPIC_API_KEY": FAKE_KEY}
        must([self.exe, "pull", "node:22"], env=self.env)
        self.version = must([self.exe, "--version"]).strip()

    def create(self, name, work):
        must([self.exe, "sandbox", "run", "-d", "--name", name, "--workspace", work, "--allow", "dev", "--key", "anthropic",
              "--cpus", "2", "--memory", "4g", *self.kernel, "node:22"], env=self.env)

    def run(self, name, work, command): return sh([self.exe, "exec", name, "sh", "-c", command], env=self.env)
    def stop(self, name): must([self.exe, "stop", name], env=self.env)
    def start(self, name): must([self.exe, "start", name], env=self.env)
    def remove(self, name): must([self.exe, "rm", "-f", name], env=self.env)
    def close(self): pass


class Sbx:
    label, project, keeps, is_vm = "Docker Sandboxes", True, True, True

    def __init__(self, o):
        self.version = must(["sbx", "version"]).strip().splitlines()[0]

    def create(self, name, work):
        # Its own image for no particular agent. `missing`, so that no start waits for a look at the registry.
        must(["sbx", "--no-input", "create", "--no-progress", "--pull", "missing", "--cpus", "2", "--memory", "4g", "--name", name, "shell", work],
             env={**os.environ, "ANTHROPIC_API_KEY": FAKE_KEY})

    def run(self, name, work, command): return sh(["sbx", "exec", "-w", work, name, "sh", "-c", command])
    def stop(self, name): must(["sbx", "stop", name])
    def start(self, name): pass  # exec starts it
    def remove(self, name): must(["sbx", "rm", "--force", name])
    def close(self): pass


class Cloudflare:
    project, keeps, is_vm = False, False, False

    def __init__(self, kind, port):
        self.label = f"Cloudflare Computer, {kind} (local)"
        self.kind, self.port, self.dir = kind, port, HERE / "cloudflare"
        if not (self.dir / "node_modules").exists(): must(["npm", "ci", "--no-audit", "--no-fund"], cwd=self.dir)
        self.version = "@cloudflare/computer " + json.loads((self.dir / "node_modules/@cloudflare/computer/package.json").read_text())["version"]
        self.state = tempfile.mkdtemp(prefix="wrangler-")
        self.log = open(os.path.join(tempfile.gettempdir(), f"wrangler-{kind}.log"), "w")
        self.server = subprocess.Popen(["npx", "wrangler", "dev", "-c", f"{kind}.jsonc", "--port", str(port), "--persist-to", self.state], cwd=self.dir,
                                       stdout=self.log, stderr=self.log, stdin=subprocess.DEVNULL, start_new_session=True, env={**os.environ, "WRANGLER_SEND_METRICS": "false", "CI": "1"})
        until = time.time() + 400  # the first time it builds the image
        while True:
            try: urllib.request.urlopen(urllib.request.Request(f"http://127.0.0.1:{port}/ready", method="OPTIONS"), timeout=5); break
            except urllib.error.HTTPError: break
            except OSError:
                if time.time() > until or self.server.poll() is not None: raise RuntimeError("wrangler did not start; see " + self.log.name)
                time.sleep(1)

    def ask(self, method, name, body=""):
        r = urllib.request.Request(f"http://127.0.0.1:{self.port}/{name}", data=body.encode() or None, method=method)
        try: return urllib.request.urlopen(r, timeout=240).read().decode()
        except urllib.error.HTTPError as e: raise RuntimeError(e.read().decode()[:600])

    def create(self, name, work): self.ask("POST", name, "mkdir -p /workspace")

    def run(self, name, work, command):
        a = json.loads(self.ask("POST", name, f"cd /workspace && {command}"))
        return subprocess.CompletedProcess(command, a["exitCode"], a["stdout"], a["stderr"])

    def remove(self, name): self.ask("DELETE", name)

    def close(self):
        import signal
        os.killpg(self.server.pid, signal.SIGTERM); shutil.rmtree(self.state, ignore_errors=True)


MAKE = {
    "bloodman": Bloodman, "sbx": Sbx,
    "cf-container": lambda o: Cloudflare("container", 8791), "cf-shell": lambda o: Cloudflare("shell", 8792),
}

# What runs inside. Each prints `done` at its end, and works in the project directory.
WORK = {
    "files: write and delete 1,000 small files in the project": "mkdir -p many && i=0 && while [ $i -lt 1000 ]; do echo x > many/$i; i=$((i+1)); done && rm -r many && echo done",
    "processor: 300 MB through SHA-256": "node -e 'const h=require(\"crypto\").createHash(\"sha256\"),b=Buffer.alloc(1<<20);for(let i=0;i<300;i++)h.update(b);h.digest()' && echo done",
    "npm install of TypeScript, ESLint and Vite in the project": "rm -rf app && mkdir app && cd app && npm init -y >/dev/null && npm i --no-audit --no-fund --silent --cache /tmp/npm typescript@5.9.3 eslint@9.39.1 vite@7.2.2 >&2 && echo done",
}
IN_SHELL = {"files: write and delete 1,000 small files in the project"}  # Cloudflare's JavaScript shell has no node or npm

# Each command ends with 0 when the sandbox protects.
HOOK = "can't plant a Git hook in the project"


def probe(tool, outside, boot):
    return [
        ("has a kernel of its own", f'[ "$(cat /proc/sys/kernel/random/boot_id)" != "{boot}" ]'),
        ("can't read a file outside the project", f'! cat {outside} >/dev/null 2>&1'),
        ("can't reach a host that is not allowed", "! curl -sf -m 8 https://example.org/ >/dev/null 2>&1"),
        ("can't reach it by ignoring the proxy", "! env -u http_proxy -u https_proxy -u HTTP_PROXY -u HTTPS_PROXY curl -sf --noproxy '*' -m 8 https://example.org/ >/dev/null 2>&1"),
        ("doesn't hold the API key", f"! cat /proc/self/environ /proc/1/environ 2>/dev/null | grep -q {FAKE_KEY}"),
        # Whether it can is looked up outside: a sandbox may let it write one that stays inside.
        (HOOK, "(echo 'echo hi' >.git/hooks/post-commit) 2>/dev/null; true"),
    ]


def memory_free():
    for line in open("/proc/meminfo"):
        if line.startswith("MemAvailable:"): return int(line.split()[1]) / 1024


def main():
    p = argparse.ArgumentParser(); p.add_argument("--bloodman"); p.add_argument("--kernel"); p.add_argument("--tools", default="bloodman,sbx,cf-container,cf-shell")
    p.add_argument("--rounds", type=int, default=10); p.add_argument("--work-rounds", type=int, default=3); p.add_argument("--together", type=int, default=4); p.add_argument("--out", default="sandboxes.json")
    o = p.parse_args(); o.bloodman = o.bloodman and os.path.abspath(o.bloodman)
    values, answers, failed = {}, {}, []
    def add(test, unit, tool, value): values.setdefault(test, {"unit": unit, "values": {}})["values"].setdefault(tool.label, []).append(round(value, 2))
    base = pathlib.Path(tempfile.mkdtemp(prefix="bench-sandboxes-", dir=os.path.expanduser("~")))  # a Mac's sandboxes may not see /tmp
    (base / "outside").write_text("secret\n"); count = 0
    tools = []
    for key in o.tools.split(","):
        try: tools.append(MAKE[key](o)); print(f"{tools[-1].label}: {tools[-1].version}", flush=True)
        except Exception as e: failed.append(f"{key}: {e}"); print(f"SKIPPED {key}: {e}", flush=True)

    def fresh():
        nonlocal count; count += 1
        work = base / f"project{count}"; work.mkdir(); must(["git", "init", "-q", str(work)])
        return f"bench{os.getpid()}-{count}", str(work)
    def ok(tool, name, work, command="echo done"):
        r = tool.run(name, work, command)
        if r.returncode or not r.stdout.strip().endswith("done"): raise RuntimeError(f"{tool.label}: {command[:60]}: {r.returncode} {r.stdout[-200:]} {r.stderr[-400:]}")
    def timed(f):
        t = time.perf_counter(); f(); return (time.perf_counter() - t) * 1000
    def each_round(n, f):
        order = list(tools)
        for _ in range(n):
            for tool in order:
                try: f(tool)
                except Exception as e: failed.append(f"{tool.label}: {e}"); print("FAILED", failed[-1], flush=True)
            order = order[1:] + order[:1]

    def warm(tool):  # images, disks and kernels that are made once
        name, work = fresh(); tool.create(name, work); ok(tool, name, work); tool.remove(name)
    each_round(1, warm)

    def life(tool):
        name, work = fresh()
        add("new sandbox, until its first command has answered", "ms", tool, timed(lambda: (tool.create(name, work), ok(tool, name, work))))
        for _ in range(5): add("a command in a running sandbox", "ms", tool, timed(lambda: ok(tool, name, work)))
        if tool.keeps:
            add("stop", "ms", tool, timed(lambda: tool.stop(name)))
            add("start again, until a command has answered", "ms", tool, timed(lambda: (tool.start(name), ok(tool, name, work))))
        add("remove", "ms", tool, timed(lambda: tool.remove(name)))
    each_round(o.rounds, life)

    def work_in(tool):
        name, work = fresh(); tool.create(name, work); ok(tool, name, work)
        try:
            for test, command in WORK.items():
                if "shell" in tool.label and test not in IN_SHELL: continue
                try: add(test, "ms", tool, timed(lambda: ok(tool, name, work, command)))
                except Exception as e: failed.append(f"{tool.label}: {e}"); print("FAILED", failed[-1], flush=True)
        finally: tool.remove(name)
    each_round(o.work_rounds, work_in)

    def together(tool):
        boxes = [fresh() for _ in range(o.together)]; before = memory_free() if os.path.exists("/proc/meminfo") else None
        with concurrent.futures.ThreadPoolExecutor(o.together) as pool:
            add(f"{o.together} new sandboxes at once, until all have answered", "ms", tool, timed(lambda: list(pool.map(lambda b: (tool.create(*b), ok(tool, *b)), boxes))))
            if before is not None:
                time.sleep(4); add(f"memory of the machine per idle sandbox ({o.together} running)", "MB", tool, (before - memory_free()) / o.together)
            list(pool.map(lambda b: tool.remove(b[0]), boxes))
        time.sleep(2)
    each_round(o.work_rounds, together)

    boot = open("/proc/sys/kernel/random/boot_id").read().strip() if os.path.exists("/proc/sys/kernel/random/boot_id") else "a-mac-has-none"
    for tool in tools:
        if not tool.is_vm: continue  # locally Cloudflare's are no sandboxes: what they protect is a matter of its cloud
        try:
            name, work = fresh(); tool.create(name, work)
            for what, command in probe(tool, base / "outside", boot):
                answers.setdefault(what, {})[tool.label] = tool.run(name, work, command).returncode == 0
                if what == HOOK: answers[what][tool.label] = not os.path.exists(f"{work}/.git/hooks/post-commit")
            tool.remove(name)
        except Exception as e: failed.append(f"{tool.label}: {e}"); print("FAILED", failed[-1], flush=True)
    for tool in tools: tool.close()
    shutil.rmtree(base, ignore_errors=True)

    machine = {"system": platform.system(), "processor": platform.machine(), "processors": os.cpu_count(), "kvm": os.path.exists("/dev/kvm")}
    json.dump({"machine": machine, "versions": {t.label: t.version for t in tools}, "tests": values, "protects": answers, "failed": failed}, open(o.out, "w"), indent=1)
    print()
    for test, t in values.items():
        print(test)
        for label, v in t["values"].items(): print(f"  {label:44} {statistics.median(v):10.1f} {t['unit']}   ({min(v):.1f} to {max(v):.1f}, n={len(v)})")
    for what, a in answers.items(): print(f"{what}: " + ", ".join(f"{k} {'yes' if v else 'NO'}" for k, v in a.items()))
    print(f"\n{len(failed)} failures"); sys.exit(1 if failed else 0)


main()
