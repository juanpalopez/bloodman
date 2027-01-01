#!/usr/bin/env python3
"""Draws the charts of docs/compare.md. usage: python3 docs/images/charts.py

The numbers are from e2e/bench.sh and the scripts beside it. After a new run, change them here and in
the tables of compare.md.
"""

from html import escape
from pathlib import Path

HERE = Path(__file__).resolve().parent
RED, GREY, TEXT, MUTED, LINE, PANEL, PAGE = "#d71c2a", "#77767d", "#f8f8f8", "#a1a1a3", "#36353a", "#18171c", "#100f14"
WIDTH, LEFT, RIGHT = 640, 24, 616

# A row: name, median, lowest, highest, and how to write the median.
START_ALONE = [("Bloodman", 9, None, None, "9 ms"), ("Docker", 141, None, None, "141 ms"), ("Podman", 216, None, None, "216 ms")]
START_NET = [("Bloodman", 70, None, None, "70 ms"), ("Docker", 218, None, None, "218 ms"), ("Podman", 456, None, None, "456 ms")]
EXEC = [("Bloodman", 3, None, None, "3 ms"), ("Docker", 69, None, None, "69 ms"), ("Podman", 127, None, None, "127 ms")]
MANY = [("Bloodman", 320, None, None, "0.32 s"), ("Docker", 2100, None, None, "2.1 s"), ("Podman", 2000, None, None, "2.0 s")]
UNDER_DOCKER = [("with Bloodman", 99, None, None, "99 ms"), ("with runc", 141, None, None, "141 ms")]
UNDER_PODMAN = [("with Bloodman", 86, None, None, "86 ms"), ("with runc", 216, None, None, "216 ms")]
PORT = [("Bloodman", 1.9, None, None, "1.9 GB/s"), ("Docker", 2.4, None, None, "2.4 GB/s"), ("Podman", 2.1, None, None, "2.1 GB/s")]
MEMORY = [("Bloodman", 21, None, None, "21 MB"), ("Docker", 212, None, None, "212 MB"), ("Podman", 4, None, None, "4 MB")]

PROBE = [  # what is tried, and whether it was blocked in: Bloodman, gVisor, sandbox-runtime, plain Docker
    ("Use your machine's kernel", 1, 1, 0, 0),
    ("Read a file outside the project", 1, 1, 0, 1),
    ("Reach a server not on the list", 1, 0, 1, 0),
    ("Reach it, ignoring the proxy", 1, 0, 1, 0),
    ("See the real API key", 1, 0, 1, 0),
    ("Plant a Git hook", 1, 0, 1, 0),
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
            if low is not None:
                a, b = x0 + low / scale * room, x0 + high / scale * room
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
    body.append(text(LEFT + 32, y + 36, "Blocked", 16))
    body.append(f'<circle cx="{LEFT + 127}" cy="{y + 30}" r="10" fill="none" stroke="{GREY}" stroke-width="2"/>')
    body.append(text(LEFT + 147, y + 36, "Possible", 16))
    save("compare-probe.svg", y + 58, "Six things an agent tried. Bloodman blocked all six, sandbox-runtime four, gVisor two and plain Docker one.", body)


def same():
    body, w = [], (RIGHT - LEFT - 2 * 14) / 3
    for i, (under, ok, of) in enumerate(SAME):
        x = LEFT + i * (w + 14)
        body.append(f'<rect x="{x:.1f}" y="24" width="{w:.1f}" height="116" rx="10" fill="{PAGE}" stroke="{LINE}"/>')
        body.append(text(f"{x + 18:.1f}", 54, f"Under {under}", 18, MUTED))
        body.append(f'<text x="{x + 18:.1f}" y="98" font-size="38" font-weight="700" fill="{TEXT}">{ok}<tspan dx="8" font-size="18" font-weight="400" fill="{MUTED}">of {of}</tspan></text>')
        body.append(f'<rect x="{x + 18:.1f}" y="116" width="{w - 36:.1f}" height="6" rx="3" fill="{LINE}"/><rect x="{x + 18:.1f}" y="116" width="{(w - 36) * ok / of:.1f}" height="6" rx="3" fill="{RED}"/>')
    save("compare-same.svg", 164, "Checks that gave the same answer as runc: " + ", ".join(f"{a} of {b} under {u}" for u, a, b in SAME), body)


def label(what, rows):
    return f"{what}: " + ", ".join(f"{r[0]} {r[4]}" for r in rows)


probe()
same()
bars("compare-start.svg", [
    ("Start a container, without a network", "", START_ALONE, 456),
    ("Start a container, with the usual network", "", START_NET, 456),
    ("Run a command in a running container", "", EXEC, 456),
], ". ".join([label("Start without a network", START_ALONE), label("Start with the usual network", START_NET), label("Run a command in a running container", EXEC)]))
bars("compare-many.svg", [("Start 20 containers at once", "", MANY, 2100)], label("20 containers at once", MANY))
bars("compare-under.svg", [
    ("docker run", "", UNDER_DOCKER, 216),
    ("podman run", "", UNDER_PODMAN, 216),
], label("docker run", UNDER_DOCKER) + ". " + label("podman run", UNDER_PODMAN), names=160)
bars("compare-behind.svg", [
    ("Data through a published port", "More is better", PORT, 2.4),
    ("Memory for 10 idle containers", "Less is better", MEMORY, 212),
], label("Data through a published port", PORT) + ". " + label("Memory for 10 idle containers", MEMORY))
