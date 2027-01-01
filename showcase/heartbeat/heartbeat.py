#!/usr/bin/env python3
"""Starts a thousand containers that have to find one heartbeat, and shows them on a page.

Every container is one cell of the logo. It can reach a few neighbours and nothing else, and none
of them gives the beat. See README.md for how it works and what its numbers do and don't say.

usage, as root: heartbeat.py BLOODMAN CELL [--count 1000] [--stay] [--result FILE]

With --engine run, each is started as people do it, with `BLOODMAN run -d ... alpine`. Then the
program may also be docker, and both get the same words.
"""
import argparse, base64, ctypes, json, math, os, pathlib, random, shutil, signal, socket, statistics, struct, subprocess, sys, tempfile, threading, time
from concurrent.futures import ThreadPoolExecutor
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

HERE = pathlib.Path(__file__).resolve().parent
RATE = 0.8          # beats a second, give or take a little for each cell
IMAGE = "docker.io/library/alpine"
NEIGHBOURS = 6      # up to 4 beside a cell, the rest anywhere, as the heart's fast fibres are
CLONE_NEWNET = 0x40000000


def place_cells(count):
    """The cells as (row, column, half of the drop), in the grid that comes closest to `count`."""
    logo = (HERE / "logo.txt").read_text().split()
    high, wide = len(logo), len(logo[0])

    def grid(rows):
        cols = max(1, round(rows * wide / high))
        found = [(r, c, logo[int((r + .5) * high / rows)][int((c + .5) * wide / cols)]) for r in range(rows) for c in range(cols)]
        return [(r, c, "#+".index(k)) for r, c, k in found if k != "."]
    return min((grid(rows) for rows in range(6, high + 1)), key=lambda cells: abs(len(cells) - count))


def choose_neighbours(cells, dice):
    at = {(r, c): i for i, (r, c, _) in enumerate(cells)}
    out = []
    for i, (r, c, _) in enumerate(cells):
        near = {at[p] for p in ((r + 1, c), (r - 1, c), (r, c + 1), (r, c - 1)) if p in at}
        while len(near) < min(NEIGHBOURS, len(cells) - 1):
            other = dice.randrange(len(cells))
            if other != i:
                near.add(other)
        out.append(sorted(near))
    return out


def listen_for_all(path):
    """A socket with a long queue. The kernel takes the length from the network namespace in which
    a socket is made, so this one is made in a fresh one and the machine's setting stays as it is."""
    libc = ctypes.CDLL(None, use_errno=True)
    made = []

    def make():
        if libc.unshare(CLONE_NEWNET) != 0:
            return
        with open("/proc/sys/net/unix/max_dgram_qlen", "w") as f:
            f.write("4096")
        s = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM)
        s.setsockopt(socket.SOL_SOCKET, 33, 16 << 20)  # SO_RCVBUFFORCE
        s.bind(path)
        s.settimeout(.2)
        made.append(s)
    t = threading.Thread(target=make)  # only this thread moves to the other namespace
    t.start(); t.join()
    if not made:
        sys.exit("heartbeat: cannot make the socket that watches the cells; are you root?")
    return made[0]


class Heart:
    def __init__(self, bloodman, cell, count, tick_ms, seed, engine="oci", jobs=None, network="none"):
        self.bloodman, self.tick, self.engine, self.network = bloodman, tick_ms / 1000, engine, network
        self.dice = random.Random(seed)
        self.pull = min(1, .5 * max(1, tick_ms / 200))  # cells that speak less often have to listen harder
        self.jobs = jobs or 2 * (os.cpu_count() or 4)
        self.cells = place_cells(count)
        self.near = choose_neighbours(self.cells, self.dice)
        self.n = len(self.cells)
        self.dir = pathlib.Path(tempfile.mkdtemp(prefix="heartbeat-", dir="/tmp"))
        self.name = self.dir.name
        self.up = [False] * self.n
        self.said = [(0., 0., 0)] * self.n   # where in its beat, when, and how many it heard
        self.first = [None] * self.n
        self.messages = self.killed = 0
        self.errors, self.events = [], []
        self.pool = ThreadPoolExecutor(self.jobs)
        self.busy = threading.Lock()
        self.locks = [threading.Lock() for _ in range(self.n)]
        self.healers = ThreadPoolExecutor(2 * (os.cpu_count() or 4))
        self.ending = False
        self.began = time.monotonic()
        try:
            self.prepare(cell)
        except BaseException:
            shutil.rmtree(self.dir)
            raise
        threading.Thread(target=self.watch, daemon=True).start()

    def words_for(self, i):
        """What the program in cell `i` gets: its name, its own speed and where it starts, and the rest."""
        return [str(i), f"{self.dice.gauss(RATE, RATE / 20):.4f}", f"{self.dice.random():.4f}", f"{self.pull:.2f}", str(round(self.tick * 1000))]

    def prepare_words(self, cell):
        subprocess.run([self.bloodman, "pull", IMAGE], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        self.words = []
        for i, near in enumerate(self.near):
            for d in (self.dir / "in" / str(i), *(self.dir / "in" / str(k) for k in near)):
                d.mkdir(exist_ok=True)
            volumes = [f"{self.dir}/root/cell:/cell:ro", f"{self.dir}/in/{i}:/in", *(f"{self.dir}/in/{k}:/to/{k}:ro" for k in [*near, "eye"])]
            self.words.append(["run", "-d", "--name", f"{self.name}-{i}", "--network", self.network, "--cap-drop", "ALL", "--memory", "16m", "--pids-limit", "8",
                               *(w for v in volumes for w in ("-v", v)), IMAGE, "/cell", *self.words_for(i)])

    def prepare(self, cell):
        root = self.dir / "root"
        for d in ("in", "to", "proc", "dev"):
            (root / d).mkdir(parents=True)
        shutil.copy(cell, root / "cell")
        (root / "cell").chmod(0o755)
        (self.dir / "state").mkdir()
        (self.dir / "in" / "eye").mkdir(parents=True)
        self.eye = listen_for_all(str(self.dir / "in" / "eye" / "s"))
        if self.engine == "run":
            self.prepare_words(cell)
            return
        subprocess.run([self.bloodman, "oci", "spec", "--bundle", str(self.dir)], check=True)
        base = json.loads((self.dir / "config.json").read_text())
        base["process"]["terminal"] = False
        base["process"]["capabilities"] = {}
        base["root"] = {"path": str(root), "readonly": True}
        base["mounts"] = [m for m in base["mounts"] if m["destination"] in ("/proc", "/dev")]
        base["linux"]["resources"].update(memory={"limit": 16 << 20}, pids={"limit": 8})
        bind = lambda to, source, how: {"destination": to, "type": "bind", "source": str(source), "options": ["bind", how]}
        for i, near in enumerate(self.near):
            own, to, bundle = (self.dir / d / str(i) for d in ("in", "to", "bundle"))
            for d in (own, to, bundle):
                d.mkdir(parents=True, exist_ok=True)
            config = json.loads(json.dumps(base))
            config["hostname"] = f"cell{i}"
            config["process"]["args"] = ["/cell", *self.words_for(i)]
            config["linux"]["cgroupsPath"] = f"/{self.name}/{i}"
            config["mounts"] += [bind("/in", own, "rw"), bind("/to", to, "ro")]
            # What it may reach is what is mounted: the inboxes of its neighbours, and the watcher's.
            for other in [*map(str, near), "eye"]:
                (to / other).mkdir()
                (self.dir / "in" / other).mkdir(exist_ok=True)
                config["mounts"].append(bind(f"/to/{other}", self.dir / "in" / other, "ro"))
            (bundle / "config.json").write_text(json.dumps(config))

    def facts(self):
        """What runs here, in words for the pages."""
        memory = os.sysconf("SC_PAGE_SIZE") * os.sysconf("SC_PHYS_PAGES") / (1 << 30)
        name = pathlib.Path(self.bloodman).name
        return {"containers": self.n, "processors": os.cpu_count(), "memory_gb": math.ceil(memory), "jobs": self.jobs, "network": self.network,
                "command": f"{name} run -d --network {self.network} … alpine /cell" if self.engine == "run" else f"{name} oci run --detach …"}

    def watch(self):
        while not self.ending:
            try:
                who, phase, at = struct.unpack("<QdQ", self.eye.recv(64))
            except TimeoutError:
                continue
            i = who & 0xffffffff
            self.said[i] = (phase, at / 1e9, who >> 32)
            self.messages += who >> 32
            if self.first[i] is None:
                self.first[i] = time.monotonic()

    def call(self, *words):
        # In a session of its own, so that Ctrl-C does not cut it short. A container keeps the files it was started with, so its errors go to a file and not a pipe.
        note = self.dir / f"error-{threading.get_ident()}-{time.monotonic_ns()}"
        with open(note, "w") as f:
            code = subprocess.run([self.bloodman, *words], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=f, start_new_session=True).returncode
        if code != 0:
            self.errors.append(note.read_text().strip()[-300:])
        note.unlink()
        return code == 0

    def start_one(self, i):
        t = time.monotonic()
        with self.locks[i]:
            if not self.up[i] and not self.ending:
                words = self.words[i] if self.engine == "run" else ["oci", "--root", str(self.dir / "state"), "run", "--detach", "--bundle", str(self.dir / "bundle" / str(i)), f"c{i}"]
                self.up[i] = self.call(*words)
        return time.monotonic() - t

    def end_one(self, i):
        with self.locks[i]:
            if self.up[i]:
                self.up[i] = False
                self.killed += 1
                self.call(*(["rm", "-f", f"{self.name}-{i}"] if self.engine == "run" else ["oci", "--root", str(self.dir / "state"), "delete", "--force", f"c{i}"]))

    def wound(self, which):
        """Kills these. They come back from the edge of the wound inwards, one ring after the other."""
        hurt = {i for i in which if 0 <= i < self.n and self.up[i]}
        for i in hurt:
            self.healers.submit(self.end_one, i)
        at = {(r, c): i for i, (r, c, _) in enumerate(self.cells)}
        beside = lambda i: (at.get((self.cells[i][0] + y, self.cells[i][1] + x)) for y, x in ((1, 0), (-1, 0), (0, 1), (0, -1)))
        wait = 1.
        while hurt:
            ring = {i for i in hurt if any(k is not None and k not in hurt and self.up[k] for k in beside(i))} or set(hurt)
            threading.Timer(wait, self.heal, [ring]).start()
            hurt -= ring
            wait += .15

    def heal(self, ring):
        for i in ring:
            if not self.ending:
                self.healers.submit(self.start_one, i)

    def timed(self, what, work, which):
        with self.busy:
            t = time.monotonic()
            took = list(self.pool.map(work, which))
            took_all = time.monotonic() - t
            self.events.append({"what": what, "count": len(which), "at_s": round(t - self.began, 3), "took_s": round(took_all, 3)})
            return took

    def start(self):
        return self.timed("start", self.start_one, [i for i in range(self.n) if not self.up[i]])

    def kill_third(self):
        alive = [i for i in range(self.n) if self.up[i]]
        self.timed("kill", self.end_one, self.dice.sample(alive, len(alive) // 3))

    def phases(self):
        """Where each cell is in its beat right now, or None for one that is silent."""
        now = time.monotonic()
        return [(p + RATE * (now - at)) % 1 if at and now - at < 3 * self.tick + .1 else None for p, at, _ in self.said]

    def together(self):
        """From 0, when every cell beats for itself, to 1, when all beat at the same moment."""
        live = [p for p in self.phases() if p is not None]
        if not live:
            return 0, 0.
        x, y = (sum(f(2 * math.pi * p) for p in live) / len(live) for f in (math.cos, math.sin))
        return len(live), math.hypot(x, y)

    def as_bytes(self):
        """One byte a cell: its place in the beat from 0 to 254, or 255 for none."""
        return bytes(255 if p is None else int(p * 255) % 255 for p in self.phases())

    def record(self):
        """Writes down what there is to see, ten times a second, for race.html."""
        self.frames = []
        while not self.ending:
            self.frames.append((round(time.monotonic() - self.began, 3), base64.b64encode(self.as_bytes()).decode()))
            time.sleep(.1)

    def reach_of(self, i):
        """What a running cell finds under /to, seen through the kernel's view of it."""
        if self.engine == "run":
            return sorted(subprocess.run([self.bloodman, "exec", f"{self.name}-{i}", "ls", "/to"], capture_output=True, text=True, check=True).stdout.split())
        pid = json.loads(subprocess.run([self.bloodman, "oci", "--root", str(self.dir / "state"), "state", f"c{i}"], capture_output=True, check=True).stdout)["pid"]
        return sorted(os.listdir(f"/proc/{pid}/root/to"))

    def end(self):
        self.ending = True
        # Whatever is being started right now gets to finish, so that it can be ended too.
        self.healers.shutdown(cancel_futures=True)
        self.pool.shutdown(cancel_futures=True)
        with ThreadPoolExecutor(2 * (os.cpu_count() or 4)) as pool:
            list(pool.map(self.end_one, [i for i in range(self.n) if self.up[i]]))
        for group in ([pathlib.Path("/sys/fs/cgroup")] if os.path.exists("/sys/fs/cgroup/cgroup.controllers") else pathlib.Path("/sys/fs/cgroup").glob("*")):
            try:
                (group / self.name).rmdir()
            except OSError:
                pass
        shutil.rmtree(self.dir)


def serve(heart, port):
    class Page(BaseHTTPRequestHandler):
        def log_message(self, *a): pass

        def answer(self, body, kind="application/json", code=200):
            self.send_response(code)
            self.send_header("Content-Type", kind); self.send_header("Content-Length", str(len(body))); self.send_header("Cache-Control", "no-store")
            self.end_headers(); self.wfile.write(body)

        def asked_here(self):
            # A site can have its own name point to this machine. Its requests carry that name.
            here = self.headers.get("Host") in {f"{name}:{self.server.server_address[1]}" for name in ("127.0.0.1", "localhost")}
            if not here:
                self.answer(b"{}", code=403)
            return here

        def do_GET(self):
            if not self.asked_here():
                return
            if self.path == "/":
                self.answer((HERE / "page.html").read_bytes(), "text/html; charset=utf-8")
            elif self.path == "/draw.js":
                self.answer((HERE / "draw.js").read_bytes(), "text/javascript; charset=utf-8")
            elif self.path == "/cells":
                self.answer(json.dumps({"rate": RATE, "cells": heart.cells, "facts": heart.facts()}).encode())
            elif self.path == "/now":
                self.answer(heart.as_bytes(), "application/octet-stream")
            elif self.path == "/facts":
                live, r = heart.together()
                self.answer(json.dumps({"live": live, "together": r, "seconds": time.monotonic() - heart.began, "messages": heart.messages, "killed": heart.killed, "events": heart.events}).encode())
            else:
                self.answer(b"{}", code=404)

        def do_POST(self):
            if not self.asked_here():
                return
            # Other sites cannot send this header without asking first, and they are never answered.
            if self.headers.get("X-Heartbeat") != "1":
                return self.answer(b"{}", code=403)
            if self.path == "/wound":
                size = max(0, min(int(self.headers.get("Content-Length") or 0), 100_000))
                heart.wound([int(n) for n in self.rfile.read(size).split()])
                return self.answer(b"{}")
            work = {"/kill": heart.kill_third, "/start": heart.start}.get(self.path)
            if work is None:
                return self.answer(b"{}", code=404)
            threading.Thread(target=work, daemon=True).start()
            self.answer(b"{}")
    server = ThreadingHTTPServer(("127.0.0.1", port), Page)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    return server.server_address[1]


def wait_together(heart, live, limit, enough=.95):
    """Seconds until `live` cells are heard and beat together, or None."""
    t = time.monotonic()
    while time.monotonic() - t < limit:
        n, r = heart.together()
        if n == live and r >= enough:
            return time.monotonic() - t
        time.sleep(.05)
    return None


def main():
    p = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    p.add_argument("bloodman"); p.add_argument("cell")
    p.add_argument("--count", type=int, default=1000, help="how many containers, roughly (default 1000)")
    p.add_argument("--engine", choices=["oci", "run"], default="oci", help="start them as bundles with `oci run` (default), or with `run -d` from an image")
    p.add_argument("--tick", type=int, help="milliseconds between the messages of a cell (default 100, more for many cells)")
    p.add_argument("--stay", action="store_true", help="keep it beating until Ctrl-C, for the page")
    p.add_argument("--port", type=int, default=8318, help="of the page, on this machine only; 0 for any")
    p.add_argument("--result", help="write the numbers to this file, as JSON")
    p.add_argument("--jobs", type=int, help="how many to start or kill at once (default two for each processor)")
    p.add_argument("--network", default="none", help="with --engine run: none (default) or bridge")
    p.add_argument("--only-start", action="store_true", help="end as soon as all beat as one")
    p.add_argument("--record", help="write what there was to see to this file, for race.html")
    p.add_argument("--seed", type=int, default=7)
    a = p.parse_args()
    if os.geteuid() != 0:
        sys.exit("heartbeat: containers need root")
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(1))
    # A processor can carry about 250 cells that speak ten times a second, with room to spare.
    tick = a.tick or max(100, round(100 * a.count / (400 * (os.cpu_count() or 1))))
    heart = Heart(shutil.which(a.bloodman) or sys.exit(f"heartbeat: there is no {a.bloodman}"), a.cell, a.count, tick, a.seed, a.engine, a.jobs, a.network)
    try:
        port = serve(heart, a.port)
        print(f"{heart.n} containers, on http://127.0.0.1:{port}", flush=True)
        heart.began = time.monotonic()
        if a.record:
            threading.Thread(target=heart.record, daemon=True).start()
        each = heart.start()
        if heart.errors:
            sys.exit(f"heartbeat: {len(heart.errors)} containers did not start, such as: {heart.errors[0]}")
        out = {**heart.facts(), "message_every_ms": tick, "start_s": heart.events[-1]["took_s"], "start_one_median_ms": round(1000 * statistics.median(each), 1)}
        print(f"all started in {out['start_s']:.1f} s", flush=True)
        took = wait_together(heart, heart.n, 60)
        out["one_beat_after_s"] = took and round(time.monotonic() - heart.began, 1)
        print(f"one beat {out['one_beat_after_s']} s after the first start" if took is not None else "no common beat within a minute", flush=True)
        before, t = heart.messages, time.monotonic(); time.sleep(3)
        out["messages_a_second"] = round((heart.messages - before) / (time.monotonic() - t))
        wrong = [i for i in heart.dice.sample(range(heart.n), min(20, heart.n)) if heart.reach_of(i) != sorted([*map(str, heart.near[i]), "eye"])]
        out["cells_that_reach_more_or_less_than_given"] = len(wrong)
        if a.stay:
            print("Ctrl-C ends it", flush=True)
            signal.pause()
        if a.only_start:
            if a.result:
                pathlib.Path(a.result).write_text(json.dumps(out, indent=2) + "\n")
            return
        heart.kill_third()
        out["killed"], out["kill_s"] = heart.events[-1]["count"], heart.events[-1]["took_s"]
        time.sleep(3)
        live, r = heart.together()
        out["still_beating"], out["still_together"] = live, round(r, 3)
        print(f"killed {out['killed']} in {out['kill_s']:.1f} s, {live} still beat, {r:.0%} together", flush=True)
        t = time.monotonic(); heart.start()
        out["start_again_s"] = heart.events[-1]["took_s"]
        took = wait_together(heart, heart.n, 60)
        out["healed_after_s"] = took and round(time.monotonic() - t, 1)
        out["errors"] = len(heart.errors)
        print(f"started them again, whole after {out['healed_after_s']} s", flush=True)
        if a.result:
            pathlib.Path(a.result).write_text(json.dumps(out, indent=2) + "\n")
        if a.record:
            time.sleep(3)  # so that the last ones are seen to fall in
            pathlib.Path(a.record).write_text(json.dumps({"name": pathlib.Path(a.bloodman).name, "rate": RATE, "cells": heart.cells, "facts": out, "events": heart.events, "frames": heart.frames}))
        ok = out["healed_after_s"] is not None and not wrong and not heart.errors and live == heart.n - out["killed"]
        sys.exit(0 if ok else 1)
    except KeyboardInterrupt:
        print()
    finally:
        print("ending the containers", flush=True)
        heart.end()


if __name__ == "__main__":
    main()
