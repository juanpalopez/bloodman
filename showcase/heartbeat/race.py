#!/usr/bin/env python3
"""Puts recordings of heartbeat.py side by side on one page that needs nothing else.

usage: race.py [--result TEXT] [--note TEXT] Docker=docker.json Bloodman=bloodman.json >race.html

At the end the page compares the two recordings. One run is only one run, so with measurements of
more, give what they say as --result. It follows the name of the winner, as in "was 3 times as fast".
"""
import argparse, json, pathlib, sys

p = argparse.ArgumentParser(description=__doc__.split("\n")[0])
p.add_argument("--result", default="", help="what the end says of the fastest, instead of the times of these recordings")
p.add_argument("--note", default="", help="a line of your own below it")
p.add_argument("recordings", nargs="+", metavar="NAME=FILE")
a = p.parse_args()
here = pathlib.Path(__file__).resolve().parent
runs = []
for word in a.recordings:
    name, file = word.split("=", 1)
    runs.append({**json.loads(pathlib.Path(file).read_text()), "name": name})
if len(runs) < 2 or len({r["facts"]["containers"] for r in runs}) != 1:
    sys.exit("race.py: give two recordings or more, all with the same number of containers")
page = (here / "race.html").read_text()
safe = lambda x: json.dumps(x).replace("</", "<\\/")
for mark, text in (("/*DRAW*/", (here / "draw.js").read_text()), ('/*NOTE*/""', safe(a.note)), ('/*RESULT*/""', safe(a.result)), ("/*RUNS*/[]", safe(runs))):
    page = page.replace(mark, text)
sys.stdout.write(page)
