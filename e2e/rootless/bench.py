#!/usr/bin/env python3
"""How much running without root costs: the published start tests, as a normal user and as root, side by side.

    python3 -I e2e/rootless/bench.py PART... --out numbers.json [--kernel /usr/local/share/vmlinuz]

Run it as a normal user who may use sudo without a password. Parts:
  one        one container: `run --rm alpine true` with and without a network, and `exec`; 20 at once
  many       196 containers with their usual network, and 990 without one, eight at a time
  crowd      only ten sandboxes at once, many times, to find commands that get no answer
  sandboxes  Bloodman's sandboxes with one allowed host: one, several at once, and through `bloodman mcp`
Two helpers start and time the commands, one as this user and one as root, so that sudo is in no time.
In each round all take their turn, and the order moves on by one.
"""
import argparse, concurrent.futures, json, os, statistics, subprocess, sys, tempfile, threading, time

ALPINE = "docker.io/library/alpine"
NODE = "docker.io/library/node:22"
ALLOWED, REFUSED = "example.com", "example.org"


# ---- the helper, which runs as the user or as root

def examine(p, command):
    """What a command is doing that gives no answer, before it is ended. To a file, because this side can't print."""
    look = lambda *c: subprocess.run(["timeout", "20", *c], capture_output=True, text=True, stdin=subprocess.DEVNULL)
    tree = [str(p.pid), *look("pgrep", "-P", str(p.pid)).stdout.split()]
    with open(f"/tmp/hang-{p.pid}", "w") as f:
        def note(title, *c): r = look(*c); print(f"== {title}: {r.returncode}\n{(r.stdout + r.stderr)[-6000:]}", file=f, flush=True)
        print("== command:", *command, file=f)
        for x in tree:
            note(f"{x} waits in", "sh", "-c", f"cat /proc/{x}/wchan; echo; cat /proc/{x}/syscall; ls -l /proc/{x}/fd; tr '\\0' ' ' </proc/{x}/cmdline")
            note(f"{x} for 3 s", "timeout", "3", "strace", "-s", "60", "-tt", "-p", x)
        if "exec" in command or "sandbox" in command:
            word = "exec" if "exec" in command else "--name"
            box = command[command.index(word) + 1]; tool = ["bloodman"]
            note("containers", *tool, "ps", "-a")
            note("another command in the same sandbox", *tool, "exec", box, "sh", "-c", "uptime; for p in /proc/[0-9]*; do echo $p $(cat $p/wchan) $(tr '\\0' ' ' <$p/cmdline); done | grep -v '] *$'")
            note("log", "sh", "-c", f"{' '.join(tool)} logs {box} | tail -40")
            note("line files", "sh", "-c", f"d=$({' '.join(tool)} inspect {box} | sed -n 's/.*\"id\": \"\\([0-9a-f]*\\)\".*/\\1/p' | head -1); find / -xdev -path \"*$d*\" -name 'line*' 2>/dev/null | xargs ls -la; ss -xp | grep line | head -60")
    p.kill()


def go(command):
    # Not `timeout=`: with it, Python only looks every 50 ms whether the command has ended.
    with tempfile.TemporaryFile() as err:  # a file, because a container may keep what it was started with
        t = time.perf_counter()
        p = subprocess.Popen(command, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE if command[-1] == "echo done" else subprocess.DEVNULL, stderr=err)
        late = threading.Timer(90, examine, [p, command]); late.start()
        said = p.communicate()[0]
        took = (time.perf_counter() - t) * 1000
        late.cancel()
        err.seek(0)
        said_wrong = err.read().decode(errors="replace")
        if "starting it again" in said_wrong:
            with open("/tmp/again.log", "a") as f: print(f"AGAIN {took:.0f} ms, exit {p.returncode}, {said_wrong.count('starting it again')} times: {said_wrong.strip()[-700:]!r}", file=f)
        err.seek(0)
        wrong = p.returncode or (command[-1] == "echo done" and said.strip() != b"done")
        return took, f"{' '.join(command)[:120]}: {p.returncode} {err.read()[-300:].decode(errors='replace')}" if wrong else None


def chain(commands):
    t, wrong = time.perf_counter(), None
    for c in commands:
        wrong = wrong or go(c)[1]
    return (time.perf_counter() - t) * 1000, wrong


def times(commands, n):
    return [chain(commands) for _ in range(n)]


def together(chains, jobs):
    """Until the last has ended, when `jobs` of them run at a time. Also how many failed."""
    with concurrent.futures.ThreadPoolExecutor(jobs) as pool:
        t = time.perf_counter()
        wrong = [w for _, w in pool.map(chain, chains) if w]
        return (time.perf_counter() - t) * 1000, wrong[0] if wrong else None, len(wrong)


def say(command):
    r = subprocess.run(command, capture_output=True, text=True, stdin=subprocess.DEVNULL, timeout=900)
    return r.returncode, r.stdout[-3000:], r.stderr[-3000:]


def mcp(command, rounds, at_once):
    """An agent's view: from asking for a sandbox until the answer of the first command in it."""
    p = subprocess.Popen(command, stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
    late = threading.Timer(600, p.kill); late.start()
    n, kept = 0, {}
    def ask(method, params):
        nonlocal n; n += 1
        p.stdin.write(json.dumps({"jsonrpc": "2.0", "id": n, "method": method, "params": params}) + "\n"); p.stdin.flush()
        return n
    def answer(i):
        while i not in kept:
            line = p.stdout.readline()
            if not line: raise RuntimeError("bloodman mcp ended")
            m = json.loads(line); kept[m.get("id")] = m
        return kept.pop(i)
    def call(tool, **a): return ask("tools/call", {"name": tool, "arguments": a})
    def text(i):
        m = answer(i)
        if "error" in m or m["result"].get("isError"): raise RuntimeError(json.dumps(m)[:400])
        return m["result"]["content"][0]["text"]
    answer(ask("initialize", {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "bench", "version": "1"}}))
    p.stdin.write('{"jsonrpc":"2.0","method":"notifications/initialized"}\n'); p.stdin.flush()
    def round_of(names):
        t = time.perf_counter()
        starts = [call("sandbox_start", image="alpine", name=x) for x in names]
        runs = []
        for i, x in zip(starts, names): text(i); runs.append(call("sandbox_exec", sandbox=x, command="echo done"))
        for i in runs: assert "done" in text(i)
        took = (time.perf_counter() - t) * 1000
        for i in [call("sandbox_remove", sandbox=x) for x in names]: text(i)
        return took
    round_of(["warm"])
    one = [round_of([f"one{i}"]) for i in range(rounds)]
    several = [round_of([f"many{i}-{k}" for k in range(at_once)]) for i in range(max(3, rounds // 2))]
    text(call("sandbox_start", image="alpine", name="net"))
    seen = {h: text(call("sandbox_exec", sandbox="net", command=f"wget -q -T 10 -O /dev/null http://{h} && echo REACHED || echo REFUSED")) for h in (ALLOWED, REFUSED)}
    text(call("sandbox_remove", sandbox="net"))
    p.stdin.close(); p.wait(60); late.cancel()
    return one, several, ["REACHED" in seen[ALLOWED], "REFUSED" in seen[REFUSED]]


if sys.argv[1:] == ["--helper"]:
    for line in sys.stdin:
        name, args = json.loads(line)
        try: r = {"ok": {"times": times, "together": together, "say": say, "mcp": mcp}[name](*args)}
        except Exception as e: r = {"failed": f"{type(e).__name__}: {e}"[:600]}
        print(json.dumps(r), flush=True)
    sys.exit()


# ---- the side that decides what to run

p = argparse.ArgumentParser(description=__doc__.split("\n")[0])
p.add_argument("parts", nargs="+", choices=["one", "many", "sandboxes", "crowd"])
p.add_argument("--out", required=True)
p.add_argument("--engines", default="bloodman,docker,podman")
p.add_argument("--users", default="user,root")
p.add_argument("--rounds", type=int, default=3)
p.add_argument("--runs", type=int, default=20, help="of one container, in each round")
p.add_argument("--counts", default="196:,990:none", help="how many at once, and with which network")
p.add_argument("--kernel", help="for sandboxes")
p.add_argument("--crowds", type=int, default=24, help="rounds of ten sandboxes at once")
o = p.parse_args()
if os.geteuid() == 0 and "user" in o.users: sys.exit("run this as a normal user")


class Helper:
    def __init__(self, *before):
        self.p = subprocess.Popen([*before, sys.executable, "-I", os.path.abspath(__file__), "--helper"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)

    def __call__(self, name, *args):
        self.p.stdin.write(json.dumps([name, args]) + "\n"); self.p.stdin.flush()
        r = json.loads(self.p.stdout.readline())
        if "failed" in r: raise RuntimeError(r["failed"])
        return r["ok"]


who = {"user": Helper(), "root": Helper(*(["sudo", "-n"] if os.geteuid() else []))}
user_docker = f"unix:///run/user/{os.getuid()}/docker.sock"
EXE = {("bloodman", "user"): ["bloodman"], ("bloodman", "root"): ["bloodman"], ("podman", "user"): ["podman"], ("podman", "root"): ["podman"],
       ("docker", "user"): ["docker", "-H", user_docker], ("docker", "root"): ["docker", "-H", "unix:///var/run/docker.sock"],
       # As in the published numbers. By itself Podman takes crun where it finds it.
       ("podman with runc", "user"): ["podman", "--runtime", "runc"], ("podman with runc", "root"): ["podman", "--runtime", "runc"]}
all_of = [(e, u) for e in o.engines.split(",") for u in o.users.split(",")]
label = lambda c: f"{c[0]}, {'as root' if c[1] == 'root' else 'without root'}"
found, failures, facts = {}, [], {}


def add(test, unit, c, values):
    found.setdefault(test, {"unit": unit, "values": {}})["values"].setdefault(label(c) if isinstance(c, tuple) else c, []).extend(values)
    json.dump({"facts": facts, "tests": found, "failures": failures}, open(o.out, "w"), indent=1)


def wrong(what):
    failures.append(what[:700]); print("FAILED", what[:700], flush=True)


def rounds(n, f, of):
    order = list(of)
    for i in range(n):
        for c in order:
            t = time.time()
            try: f(c, i)
            except Exception as e: wrong(f"{c}: {e}")
            if time.time() - t > 60: print(f"round {i}, {label(c)}: {time.time() - t:.0f} s", flush=True)
        order = order[1:] + order[:1]


def call(c, *words): return [*EXE[c], *words]


def must(c, *words):
    code, out, err = who[c[1]]("say", call(c, *words))
    if code: raise RuntimeError(f"{words}: {code} {out[-300:]} {err[-500:]}")
    return out


def timed(test, c, chain_, n):
    r = who[c[1]]("times", chain_, n)
    for _, w in r:
        if w: wrong(f"{test}, {label(c)}: {w}"); break
    add(test, "ms", c, [t for t, w in r if not w])


for c in all_of if {"one", "many"} & set(o.parts) else []:
    try:
        must(c, "pull", ALPINE)
        # The first start of all also makes what the later ones find, such as a user's own network.
        t, w = who[c[1]]("times", [call(c, "run", "--rm", ALPINE, "true")], 1)[0]
        if w: raise RuntimeError(w)
        facts[label(c)] = {"version": must(c, "--version").strip(), "first start, ms": round(t, 1)}
        if c[0] == "docker": facts[label(c)]["set up"] = must(c, "info", "-f", "{{.Driver}} {{.DefaultRuntime}} cgroup{{.CgroupVersion}} {{.CgroupDriver}} {{.SecurityOptions}}").strip()
        if c[0].startswith("podman"): facts[label(c)]["set up"] = must(c, "info", "-f", "{{.Store.GraphDriverName}} {{.Host.OCIRuntime.Name}} cgroup{{.Host.CgroupsVersion}} {{.Host.CgroupManager}} rootless={{.Host.Security.Rootless}}").strip()
        if c[0] == "bloodman" and c[1] == "user":
            # Root in there has to be this user outside.
            facts[label(c)]["who root is"] = who["user"]("say", call(c, "run", "--rm", ALPINE, "cat", "/proc/self/uid_map"))[1].split()
    except Exception as e: wrong(f"{label(c)} can't be measured: {e}"); all_of = [x for x in all_of if x != c]
for k, v in facts.items(): print(k, v, flush=True)

if "one" in o.parts:
    stays = lambda c: "stays-" + c[0].replace(" ", "-")
    for c in all_of: must(c, "run", "-d", "--name", stays(c), ALPINE, "sleep", "10000")
    for test, words in (("`run --rm alpine true`, usual network", ["run", "--rm", ALPINE, "true"]),
                        ("`run --rm alpine true`, no network", ["run", "--rm", "--network", "none", ALPINE, "true"]),
                        ("`exec ... true` in a running container", ["exec", None, "true"])):
        def one(c, i):
            command = call(c, *(w or stays(c) for w in words))
            who[c[1]]("times", [command], 2)
            timed(test, c, [command], o.runs)
        rounds(o.rounds, one, all_of)
    for c in all_of: must(c, "rm", "-f", stays(c))
    def twenty(c, i):
        t, w, n = who[c[1]]("together", [[call(c, "run", "--rm", ALPINE, "true")]] * 20, 20)
        if w: wrong(f"20 at once, {label(c)}: {n} failed, such as {w}")
        else: add("20 containers at once, until the last has ended", "ms", c, [t])
    rounds(3 * o.rounds, twenty, all_of)

if "many" in o.parts:
    # The options are those of the published race, showcase/heartbeat. Its program is left out: these only sleep.
    shared = tempfile.mkdtemp(prefix="race-"); os.chmod(shared, 0o755)
    for k in range(8): os.mkdir(f"{shared}/{k}")
    def race(count, network):
        def run(c, i):
            names = [f"race{i}-{k}" for k in range(count)]
            words = [*(["--network", network] if network else []), "--cap-drop", "ALL", "--memory", "16m", "--pids-limit", "8",
                     *(w for k in range(8) for w in ("-v", f"{shared}/{k}:/to/{k}:ro")), ALPINE, "sleep", "10000"]
            try:
                t, w, n = who[c[1]]("together", [[call(c, "run", "-d", "--name", x, *words)] for x in names], 8)
                up = len(must(c, "ps", "-q").split())
                test = f"{count} containers, {'no' if network == 'none' else 'usual'} network, until the last one runs"
                print(f"{test}: {label(c)}: {t / 1000:.1f} s, {up} run", flush=True)
                if w or up != count: wrong(f"{test}, {label(c)}: {up} run, {n} failed, such as {w}")
                else: add(test, "ms", c, [t])
            finally:
                end = ["rm", "-f", *(["-t", "0"] if c[0].startswith("podman") else [])]
                who[c[1]]("together", [[call(c, *end, *names[k:k + 20])] for k in range(0, count, 20)], 4)
                time.sleep(5)
        return run
    for word in o.counts.split(","):
        count, _, network = word.partition(":")
        rounds(o.rounds, race(int(count), network), all_of)

if {"sandboxes", "crowd"} & set(o.parts):
    work = tempfile.mkdtemp(prefix="project-")
    kernel = ["--kernel", o.kernel] if o.kernel else []
    boxes = [("bloodman", u) for u in o.users.split(",")]
    base = ["sandbox", "run", *kernel, "--workspace", work, "--allow", ALLOWED]
    made = 0
    def new(c, image):
        global made; made += 1
        return f"box{made}", [call(c, *base, "-d", "--name", f"box{made}", image), call(c, "exec", f"box{made}", "sh", "-c", "echo done")]
    for c in boxes:
        facts[label(c)] = {"version": must(c, "--version").strip()}
        for image in (ALPINE, NODE):
            must(c, "pull", image); name, both = new(c, image); who[c[1]]("times", [both[0]], 1)
            if image == ALPINE:
                # The filter has to be on: one host is allowed, and nothing else.
                see = lambda h: who[c[1]]("say", call(c, "exec", name, "sh", "-c", f"wget -q -T 10 -O /dev/null http://{h} && echo REACHED || echo REFUSED"))[1].strip()
                facts[label(c)]["filter"] = {ALLOWED: see(ALLOWED), REFUSED: see(REFUSED), "log": must(c, "sandbox", "log", name).strip().splitlines()[-4:]}
                facts[label(c)]["kernel inside"] = who[c[1]]("say", call(c, "exec", name, "uname", "-r"))[1].strip()
                if facts[label(c)]["filter"][ALLOWED] != "REACHED" or facts[label(c)]["filter"][REFUSED] != "REFUSED": wrong(f"the filter of {label(c)}: {facts[label(c)]}")
            must(c, "rm", "-f", name)
        print(label(c), facts[label(c)], flush=True)
    def life(c, i):
        for image, what in ((ALPINE, "alpine"), (NODE, "node:22")):
            name, both = new(c, image)
            timed(f"new sandbox ({what}), until its first command has answered", c, both, 1)
            if image == ALPINE: timed("a command in a running sandbox", c, [both[1]], 5)
            must(c, "rm", "-f", name)
        timed("`sandbox run --rm alpine true`, from start to end", c, [call(c, *base, "--rm", ALPINE, "true")], 1)
    if "sandboxes" in o.parts: rounds(4 * o.rounds, life, boxes)
    for count in (4, 10) if "sandboxes" in o.parts else (10,):
        def several(c, i):
            group = [new(c, ALPINE) for _ in range(count)]
            t, w, n = who[c[1]]("together", [b for _, b in group], count)
            if w: wrong(f"{count} sandboxes at once, {label(c)}: {n} failed, such as {w}")
            else: add(f"{count} new sandboxes at once, until all have answered", "ms", c, [t])
            must(c, "rm", "-f", *(x for x, _ in group))
        rounds(2 * o.rounds if "sandboxes" in o.parts else o.crowds, several, boxes)
    def agent(c, i):
        one, four, filter_on = who[c[1]]("mcp", ["bloodman", "mcp", "--workspace", work, "--allow", ALLOWED, *kernel], 6, 4)
        add("through `bloodman mcp`: from asking for a sandbox to its first answer", "ms", c, one)
        add("through `bloodman mcp`: 4 sandboxes at once, until all have answered", "ms", c, four)
        facts[label(c)].setdefault("filter through mcp (allowed host reached, other refused)", []).append(filter_on)
        if filter_on != [True, True]: wrong(f"the filter through mcp, {label(c)}: {filter_on}")
    if "sandboxes" in o.parts: rounds(2, agent, boxes)

add_to = {"machine": {"processors": os.cpu_count(), "kernel": os.uname().release, "memory_gb": round(os.sysconf("SC_PAGE_SIZE") * os.sysconf("SC_PHYS_PAGES") / 2**30, 1),
                      "processor": next((l.split(":")[1].strip() for l in open("/proc/cpuinfo") if l.startswith("model name")), "")}}
facts.update(add_to)
json.dump({"facts": facts, "tests": found, "failures": failures}, open(o.out, "w"), indent=1)
for test, t in found.items():
    print(f"\n{test}")
    for name, v in t["values"].items():
        if v: print(f"  {name:26}{statistics.median(v):10.1f} {t['unit']}   ({min(v):.1f} to {max(v):.1f}, n={len(v)})")
print(f"\n{len(failures)} failures")
