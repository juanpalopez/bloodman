#!/usr/bin/env python3
"""Puts recordings of heartbeat.py side by side on one page that needs nothing else.

usage: race.py Docker=docker.json Bloodman=bloodman.json >race.html
"""
import json, pathlib, sys

here = pathlib.Path(__file__).resolve().parent
runs = []
for word in sys.argv[1:]:
    name, file = word.split("=", 1)
    runs.append({**json.loads(pathlib.Path(file).read_text()), "name": name})
if len(runs) < 2 or len({r["facts"]["containers"] for r in runs}) != 1:
    sys.exit("race.py: give two recordings or more, all with the same number of containers")
page = (here / "race.html").read_text()
data = json.dumps(runs).replace("</", "<\\/")
sys.stdout.write(page.replace("/*DRAW*/", (here / "draw.js").read_text()).replace("/*RUNS*/[]", data))
