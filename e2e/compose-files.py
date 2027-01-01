#!/usr/bin/env python3
"""Compares what Bloodman and Docker Compose make of the projects in compose-files/.
usage: e2e/compose-files.py out/bloodman    (needs docker compose, but no Docker engine and no root)"""
import json, os, subprocess, sys
B = os.path.realpath(sys.argv[1])
HERE = os.path.join(os.path.dirname(os.path.realpath(__file__)), "compose-files")
ENV = {**os.environ, "HOSTV": "from here"}
PROJECTS = ["wp", "flask", "stack", "stack|--profile|jobs", "stack|--profile|*", "built", "over", "over|-f|compose.yaml|-f|more.yaml", "over|-p|other",
    "Dir.With_Caps", "ext", "interp", "bad1", "bad2", "bad3", "bad4"]
def run(cmd, d): 
    p = subprocess.run(cmd, cwd=d, capture_output=True, text=True, env=ENV); return p.returncode, p.stdout, p.stderr
def port(p):
    if isinstance(p, dict): return (p.get("host_ip", ""), str(p.get("published", "")), str(p["target"]), p.get("protocol", "tcp"))
    proto = "tcp"
    if "/" in p: p, proto = p.split("/")
    q = p.split(":"); return (":".join(q[:-2]), q[-2] if len(q) > 1 else "", q[-1], proto)
def ports(all):
    out = []
    for p in map(port, all):
        if "-" not in p[2]: out.append(p); continue
        (a, b), (c, d) = ([int(n) for n in x.split("-")] for x in p[1:3]); out += [(p[0], str(a + i), str(c + i), p[3]) for i in range(d - c + 1)]
    return sorted(out)
def vol(v):
    if isinstance(v, dict): return (v.get("source", ""), v["target"], str(v.get("read_only", False)).lower() == "true")
    q = v.split(":"); return ("", q[0], False) if len(q) == 1 else (q[0], q[1], len(q) > 2 and "ro" in q[2].split(","))
def words(x):
    import shlex
    return x if isinstance(x, list) else shlex.split(x) if x else None
def span(x):
    import re
    return sum(float(n) * {"h": 3600, "m": 60, "s": 1, "ms": .001}[u] for n, u in re.findall(r"([\d.]+)(ms|h|m|s)", x or ""))
def building(b):
    if not b: return None
    args = {k: ENV.get(k) if v is None else str(v) for k, v in (b.get("args") or {}).items()}
    return [b.get("context"), b.get("dockerfile") or ("" if b.get("dockerfile_inline") else "Dockerfile"), b.get("dockerfile_inline"), {k: v for k, v in args.items() if v is not None}, b.get("target"), sorted(b.get("tags") or []), b.get("labels") or {}]
def norm(s):
    h = s.get("healthcheck") or {}
    o = {"image": s.get("image"), "command": words(s.get("command")), "entrypoint": words(s.get("entrypoint")),
      "build": building(s.get("build")), "env": {k: v for k, v in (s.get("environment") or {}).items()}, "labels": s.get("labels") or {},
      "ports": ports(s.get("ports") or []), "volumes": sorted(map(vol, s.get("volumes") or [])),
      "nets": sorted(s.get("networks") or ["default"]) if not s.get("network_mode") else s["network_mode"],
      "after": {k: (v or {}).get("condition", "service_started") for k, v in ({n: {} for n in s.get("links") or []} | (s.get("depends_on") or {})).items()},
      "restart": s.get("restart"), "health": [["CMD-SHELL", h["test"]] if isinstance(h.get("test"), str) else h.get("test"), span(h.get("interval")), str(h.get("retries", ""))]}
    for k in ("user", "working_dir", "container_name", "hostname", "cap_add", "stop_signal"): o[k] = s.get(k)
    for k in ("read_only", "tty", "init", "privileged", "stdin_open"): o[k] = str(s.get(k, False)).lower()
    return o
bad = 0
for name, *args in [a.split("|") for a in PROJECTS]:
    d = os.path.join(HERE, name)
    rb, b, eb = run([B, "compose", *args, "config", "--json"], d); rd, x, ed = run(["docker", "compose", *args, "config", "--format", "json"], d)
    if rb or rd:
        same = bool(rb) == bool(rd); bad += not same
        print("both refuse" if same else "DIFFERS", name, args, "|", eb.strip()[-160:], "|", ed.strip()[-160:]); continue
    b, x = json.loads(b), json.loads(x); diff = []
    if b["name"] != x["name"]: diff.append(("name", b["name"], x["name"]))
    if set(b["services"]) != set(x["services"]): diff.append(("services", sorted(b["services"]), sorted(x["services"])))
    for n in set(b["services"]) & set(x["services"]):
        p, q = norm(b["services"][n]), norm(x["services"][n])
        diff += [(n, k, p[k], q[k]) for k in p if p[k] != q[k]]
    for kind in ("volumes", "networks"):
        p = {k: v.get("name") for k, v in (b.get(kind) or {}).items()}; q = {k: v.get("name") for k, v in (x.get(kind) or {}).items()}
        if any(p.get(k) != v for k, v in q.items()): diff.append((kind, p, q))
    print("same  " if not diff else "DIFFERS", name, args); bad += bool(diff)
    for i in diff: print("   ", i)
print(bad, "differ")
sys.exit(bad > 0)
