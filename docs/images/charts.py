#!/usr/bin/env python3
"""Draws the charts of docs/compare.md. usage: python3 docs/images/charts.py

The times are in benchmarks.json, from e2e/bench.sh. The thin line on a bar goes from the lowest to the
highest run. It prints the texts that describe the charts, for compare.md.
"""

import json
from html import escape
from pathlib import Path

HERE = Path(__file__).resolve().parent
RED, GREY, TEXT, MUTED, LINE, PANEL, PAGE = "#d71c2a", "#77767d", "#f8f8f8", "#a1a1a3", "#36353a", "#18171c", "#100f14"
WIDTH, LEFT, RIGHT = 640, 24, 616

NAMES = {"bloodman": "Bloodman", "docker": "Docker", "podman with runc": "Podman", "containerd": "containerd"}


def rows(test, names=None):
    """A row: name, median, lowest, highest, and how to write the median."""
    found = {d["program"]: d for d in json.loads((HERE / "benchmarks.json").read_text()) if d["test"].startswith(test)}
    out = []
    for program, name in (names or {n: NAMES[n] for n in ("bloodman", "docker", "podman with runc")}).items():
        d = found[program]
        m = d["median"]
        shown = f"{m / 1000:.1f} s" if "20 " in test else f"{m:.1f} s" if d["unit"] == "s" else f"{m:.1f} {d['unit']}" if m < 10 and m % 1 else f"{m:.0f} {d['unit']}"
        out.append((name, m, d["low"], d["high"], shown))
    return out


# Podman's usual runtime, crun, didn't run on the first machine, so its times are from a second one, in a chart of their own.
FAST = {n: NAMES[n] for n in ("bloodman", "docker", "containerd")}
BOTH = {n: NAMES[n] for n in ("bloodman", "docker")}
START_NET = rows("`run --rm alpine true`, usual", BOTH)
START_ALONE = rows("`run --rm alpine true`, no", FAST)
EXEC = rows("`exec", FAST)
MANY = rows("20 containers", BOTH)
PODMAN = [rows(f"Second machine: {t}", {"bloodman": "Bloodman", "podman with crun": "Podman"}) for t in ("start, usual", "start, no", "command", "20 ")]
RACE = [rows(f"{n} containers", {"bloodman": "Bloodman", "docker": "Docker"}) for n in (196, 990)]
PORT = rows("4 GB")
MEMORY = rows("Engine memory, 10", NAMES)
UNDER = [(f"{command}", rows("`run --rm alpine true`, no", {with_it: "with Bloodman", without: "with runc"})) for command, with_it, without in (
    ("docker run", "docker with bloodman as runtime", "docker"),
    ("ctr run (containerd)", "containerd with bloodman", "containerd"))]

PROBE = [  # what is protected, and whether it was in: Bloodman, gVisor, sandbox-runtime, plain Docker
    ("Your kernel is out of reach", 1, 1, 0, 0),
    ("Your other files are hidden", 1, 1, 0, 1),
    ("Only allowed sites open", 1, 0, 1, 0),
    ("No way around that list", 1, 0, 1, 0),
    ("The real API key stays out", 1, 0, 1, 0),
    ("Git hooks can't be changed", 1, 0, 1, 0),
]
TOOLS = ["Bloodman", "gVisor", "sandbox-runtime", "Docker"]
SAME = [("Docker", 45, 45), ("Podman", 41, 41), ("containerd", 36, 36)]


def text(x, y, s, size=18, fill=TEXT, weight=400, anchor="start"):
    return f'<text x="{x}" y="{y}" font-size="{size}" fill="{fill}" font-weight="{weight}" text-anchor="{anchor}">{escape(s)}</text>'


def save(name, height, label, body):
    (HERE / name).write_text(
        f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {WIDTH} {height}" width="{WIDTH}" height="{height}" role="img" aria-label="{escape(label)}" '
        f'font-family="Inter,system-ui,-apple-system,\'Segoe UI\',sans-serif">\n<rect width="{WIDTH}" height="{height}" rx="14" fill="{PANEL}"/>\n' + "\n".join(body) + "\n</svg>\n")


def bar(x, y, w, h, fill):
    """Square at the baseline, round at the end of the data."""
    r = min(4, w / 2)
    return f'<path fill="{fill}" d="M{x} {y}h{w - r:.1f}a{r:.1f} {r:.1f} 0 0 1 {r:.1f} {r:.1f}v{h - 2 * r:.1f}a{r:.1f} {r:.1f} 0 0 1 -{r:.1f} {r:.1f}h-{w - r:.1f}z"/>'


def bars(name, groups, label, names=116):
    """Groups of bars. Those with the same `scale` can be compared by length."""
    body, y = [], 20
    for title, note, rows, scale in groups:
        body.append(text(LEFT, y + 20, title, 20, weight=600))
        if note:
            body.append(text(LEFT, y + 43, note, 17, MUTED))
            y += 23
        y += 36
        x0, room = LEFT + names, RIGHT - LEFT - names - 100
        body.append(f'<path d="M{x0 - .5} {y - 2}v{len(rows) * 32}" stroke="{LINE}"/>')
        for who, value, low, high, shown in rows:
            w = max(3, value / scale * room)
            first = "Bloodman" in who
            body.append(text(x0 - 12, y + 19, who, 19, TEXT if first else MUTED, 600 if first else 400, "end"))
            body.append(bar(x0, y + 4, w, 18, RED if first else GREY))
            end = x0 + w
            a, b = x0 + low / scale * room, x0 + high / scale * room
            if b - a > 4:
                body.append(f'<path d="M{a:.1f} {y + 13}H{b:.1f}M{a:.1f} {y + 9}v8M{b:.1f} {y + 9}v8" stroke="{TEXT}" stroke-width="1.5" fill="none"/>')
                end = max(end, b)
            body.append(text(f"{end + 10:.1f}", y + 19, shown, 19, TEXT, 600 if first else 400))
            y += 32
        y += 18
    save(name, y + 4, label, body)


def probe():
    left, step = 276, 85
    body = []
    for i, tool in enumerate(TOOLS):
        x = left + step * i + step / 2
        for j, part in enumerate(tool.split("-") if "-" in tool else [tool]):
            body.append(text(x, (30 if "-" in tool else 50) + j * 20, part + ("-" if "-" in tool and j == 0 else ""), 17, TEXT if i == 0 else MUTED, 600 if i == 0 else 400, "middle"))
    y = 68
    for what, *blocked in PROBE:
        body.append(f'<path d="M{LEFT} {y}H{RIGHT}" stroke="{LINE}"/>')
        body.append(text(LEFT, y + 31, what, 18))
        for i, b in enumerate(blocked):
            x, m = left + step * i + step / 2, y + 25
            if b:
                body.append(f'<circle cx="{x}" cy="{m}" r="13" fill="{TEXT}"/><path d="M{x - 5.5} {m + .5}l4 4 7.5 -8.5" fill="none" stroke="{PANEL}" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round"/>')
            else:
                body.append(f'<circle cx="{x}" cy="{m}" r="12" fill="none" stroke="{GREY}" stroke-width="2"/>')
        y += 50
    body.append(f'<path d="M{LEFT} {y}H{RIGHT}" stroke="{LINE}"/>')
    body.append(f'<circle cx="{LEFT + 11}" cy="{y + 30}" r="11" fill="{TEXT}"/><path d="M{LEFT + 6} {y + 30.5}l3.5 3.5 6.5 -7.5" fill="none" stroke="{PANEL}" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"/>')
    body.append(text(LEFT + 32, y + 36, "Protected", 16))
    body.append(f'<circle cx="{LEFT + 141}" cy="{y + 30}" r="10" fill="none" stroke="{GREY}" stroke-width="2"/>')
    body.append(text(LEFT + 161, y + 36, "Not protected", 16))
    save("compare-probe.svg", y + 58, "Six protections. Bloodman has all six, sandbox-runtime four, gVisor two and plain Docker one.", body)


def same():
    body, w = [], (RIGHT - LEFT - 2 * 14) / 3
    for i, (under, ok, of) in enumerate(SAME):
        x = LEFT + i * (w + 14)
        body.append(f'<rect x="{x:.1f}" y="24" width="{w:.1f}" height="116" rx="10" fill="{PAGE}" stroke="{LINE}"/>')
        body.append(text(f"{x + 18:.1f}", 54, f"Under {under}", 18, MUTED))
        body.append(f'<text x="{x + 18:.1f}" y="98" font-size="38" font-weight="700" fill="{TEXT}">{ok}<tspan dx="8" font-size="18" font-weight="400" fill="{MUTED}">of {of}</tspan></text>')
        body.append(f'<rect x="{x + 18:.1f}" y="116" width="{w - 36:.1f}" height="6" rx="3" fill="{LINE}"/><rect x="{x + 18:.1f}" y="116" width="{(w - 36) * ok / of:.1f}" height="6" rx="3" fill="{RED}"/>')
    save("compare-same.svg", 164, "Checks that gave the same answer as runc: " + ", ".join(f"{a} of {b} under {u}" for u, a, b in SAME), body)


probe()
same()
def most(*groups):
    return max(r[3] for g in groups for r in g)


def chart(name, groups, names=116):
    """Draws groups of (title, note, rows, scale) and prints what compare.md says for those who can't see it."""
    label = ". ".join(title + ": " + ", ".join(f"{r[0]} {r[4]}" for r in found) for title, _, found, _ in groups) + "."
    bars(name, groups, label, names)
    print(f"![{label}](images/{name})\n")


times = most(START_NET, START_ALONE, EXEC)
chart("compare-start.svg", [
    ("Start a container", "", START_NET, times),
    ("Start one without a network", "", START_ALONE, times),
    ("Run a command in a running container", "", EXEC, times),
])
chart("compare-many.svg", [("Start 20 containers at once", "", MANY, most(MANY))])
times = most(*PODMAN[:3])
chart("compare-podman.svg", [
    ("Start a container", "", PODMAN[0], times),
    ("Start one without a network", "", PODMAN[1], times),
    ("Run a command in a running container", "", PODMAN[2], times),
    ("Start 20 containers at once", "", PODMAN[3], most(PODMAN[3])),
])
chart("compare-race.svg", [
    ("196 containers, usual network", "", RACE[0], most(*RACE)),
    ("990 containers, no network", "", RACE[1], most(*RACE)),
])
chart("compare-under.svg", [(title, "", found, most(*(u for _, u in UNDER))) for title, found in UNDER], names=160)
chart("compare-ports-memory.svg", [
    ("Data through a published port", "More is better", PORT, most(PORT)),
    ("Memory of the engine for 10 idle containers", "Less is better", MEMORY, most(MEMORY)),
])
