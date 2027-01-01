#!/usr/bin/env python3
"""Where the time of a command in a running sandbox goes.

    python3 -I e2e/rivals/where.py --bloodman /usr/local/bin/bloodman --kernel /usr/local/share/vmlinuz

Sets the command beside the program's own start and a command in an ordinary container, which has no virtual
machine, and then shows the waits of one command as strace sees them from the host.
"""
import argparse, os, re, statistics, subprocess, tempfile, time

p = argparse.ArgumentParser()
p.add_argument("--bloodman", default="bloodman")
p.add_argument("--kernel")
p.add_argument("--tries", type=int, default=50)
p.add_argument("--quiet", type=int, default=35, help="seconds without a command before the last measurement")
o = p.parse_args()
vm, plain = f"where{os.getpid()}-vm", f"where{os.getpid()}-plain"


def must(*a):
    r = subprocess.run(a, capture_output=True, text=True, timeout=300)
    if r.returncode: raise SystemExit(f"{a}: {r.returncode} {r.stdout[-300:]} {r.stderr[-600:]}")
    return r.stdout


def show(what, n, *a):
    times = []
    for _ in range(n):
        t = time.perf_counter(); must(*a); times.append((time.perf_counter() - t) * 1000)
    print(f"{what:52}{statistics.median(times):8.1f} ms   ({min(times):.1f} to {max(times):.1f}, n={n})", flush=True)


with tempfile.TemporaryDirectory() as work:
    try:
        must(o.bloodman, "pull", "node:22")
        must(o.bloodman, "sandbox", "run", "-d", "--name", vm, "--workspace", work, "--cpus", "2", "--memory", "4g", *(["--kernel", o.kernel] if o.kernel else []), "node:22")
        must(o.bloodman, "run", "-d", "--name", plain, "node:22", "sleep", "1000")
        inside = [o.bloodman, "exec", vm]
        must(*inside, "true")
        show("the program alone (--version)", o.tries, o.bloodman, "--version")
        show("`true` in an ordinary container", o.tries, o.bloodman, "exec", plain, "true")
        show("`true` in a sandbox", o.tries, *inside, "true")
        show("`sh -c 'echo done'` in a sandbox", o.tries, *inside, "sh", "-c", "echo done")
        show("200 times `/bin/true` in one command", 5, *inside, "sh", "-c", "i=0; while [ $i -lt 200 ]; do /bin/true; i=$((i+1)); done")
        time.sleep(o.quiet)
        show(f"the first one after {o.quiet} s of quiet", 1, *inside, "true")
        trace = os.path.join(work, "trace")
        must("strace", "-f", "-ttt", "-s", "24", "-o", trace, *inside, "true")
        lines = [m.groups() for m in (re.match(r"(\d+) +(\d+\.\d+) (.*)", l) for l in open(trace, errors="replace")) if m]
        start = float(lines[0][1]); last = {}
        print(f"\none command under strace: {len(lines)} calls, {(float(lines[-1][1]) - start) * 1000:.1f} ms. Calls after which a process was silent for over 0.5 ms, and those on the line:")
        rows = []
        for who, at, what in lines:
            at = (float(at) - start) * 1000
            if who in last and at - last[who][0] > 0.5: rows.append((last[who][0], who, f"{at - last[who][0]:7.1f} ms  {last[who][1]}"))
            if re.match(r"(connect|execve|exit_group)\(|(read|write|sendto|recvfrom)\(\d+, \"[RHOCE]\\", what): rows.append((at, who, f"{'':10}  {what}"))
            last[who] = (at, what)
        for at, who, what in sorted(rows): print(f"{at:8.1f}  {who}  {what[:150]}")
    finally:
        subprocess.run([o.bloodman, "rm", "-f", vm, plain], capture_output=True)
