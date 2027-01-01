#!/usr/bin/env python3
"""Builds the docs site: one index.html from the Markdown files in docs/.

usage: pip install markdown && python3 docs/site/build.py [OUTPUT]
"""
import html, re, sys
from pathlib import Path
import markdown

SITE = Path(__file__).resolve().parent
DOCS = SITE.parent
NAV = [
    ("Start", ["index", "install", "containers", "sandboxes", "agents"]),
    ("Go further", ["docker", "oci", "how-it-works", "compare"]),
    ("Look up", ["commands", "security", "troubleshooting"]),
]
HOME_TITLE = "Containers, and sandboxes for AI agents"
PAGES = [p for _, group in NAV for p in group]


def slug(text):
    return re.sub(r"[^a-z0-9]+", "-", re.sub(r"<[^>]+>|&\w+;", "", text).lower()).strip("-")


def github_slug(text):
    return re.sub(r"[^\w\- ]", "", text.lower()).strip().replace(" ", "-")


def code(match):
    lang, text = match[1] or "text", html.unescape(match[2]).rstrip("\n")
    out = []
    for line in text.split("\n"):
        e = html.escape(line)
        if lang == "console":
            e = f'<i>$ </i><b>{html.escape(line[2:])}</b>' if line.startswith("$ ") else f"<s>{e}</s>"
        elif lang == "bash":
            e = re.sub(r"(^|\s)(# .*)$", r"\1<s>\2</s>", e)
        out.append(e)
    copy = "" if lang == "text" else '<button class="copy" type="button">Copy</button>'
    return f'<div class="code" data-lang="{lang}"><pre tabindex="0"><code>{chr(10).join(out)}</code></pre>{copy}</div>'


def alert(match):
    kind = match[1].capitalize()
    return f'<aside class="note {match[1].lower()}"><strong>{kind}</strong><p>{match[2]}</aside>'


def page(name):
    md = (DOCS / f"{name}.md").read_text()
    body = markdown.markdown(md, extensions=["tables", "fenced_code", "sane_lists"])
    body = re.sub(r'<pre><code(?: class="language-(\w+)")?>(.*?)</code></pre>', code, body, flags=re.S)
    body = re.sub(r"<blockquote>\s*<p>\[!(\w+)\]\s*(.*?)</blockquote>", alert, body, flags=re.S)
    body = re.sub(r"<table>(.*?)</table>", r'<div class="scroll"><table>\1</table></div>', body, flags=re.S)
    picture = lambda m: f'<div class="scroll figure" tabindex="0">{(DOCS / m[1]).read_text()}</div>'
    body = re.sub(r'<p><img alt="[^"]*" src="(images/[^"]+\.svg)" /></p>', picture, body)
    anchors = {}

    def heading(m):
        text = re.sub(r"<[^>]+>", "", html.unescape(m[2]))
        anchors[github_slug(text)] = id_ = f"{name}-{slug(text)[:60].strip('-')}"
        return f'<h{m[1]} id="{id_}">{m[2]}</h{m[1]}>'

    body = re.sub(r"<h([23])>(.*?)</h\1>", heading, body)
    title = re.search(r"<h1>(.*?)</h1>", body)[1]
    return title, body, anchors


def build():
    pages = {p: page(p) for p in PAGES}

    def link(m):
        target, anchor = m[1], m[2]
        if target not in pages:
            sys.exit(f"broken link to {target}.md")
        if anchor and anchor not in pages[target][2]:
            sys.exit(f"broken link to {target}.md#{anchor}")
        return f'href="#{pages[target][2][anchor] if anchor else target}"'

    nav, main = [], []
    for group, names in NAV:
        nav.append(f"<h2>{group}</h2>" + "".join(f'<a href="#{n}">{"Overview" if n == "index" else pages[n][0]}</a>' for n in names))
    for i, name in enumerate(PAGES):
        title, body, _ = pages[name]
        body = re.sub(r'href="([\w-]+)\.md(?:#([\w-]+))?"', link, body)
        if name == "index":
            start = ('<p class="go"><a class="bm-button" href="#sandboxes">Start a sandbox</a>'
                     '<a class="bm-button bm-button-secondary" href="#install">Install</a></p>')
            body = body.replace("<h1>Bloodman</h1>", f"<h1>{HOME_TITLE}</h1>").replace("</p>", "</p>" + start, 1)
        ends = ""
        if i:
            ends += f'<a href="#{PAGES[i-1]}"><span>Previous</span>{"Overview" if i == 1 else pages[PAGES[i-1]][0]}</a>'
        if i + 1 < len(PAGES):
            ends += f'<a class="next" href="#{PAGES[i+1]}"><span>Next</span>{pages[PAGES[i+1]][0]}</a>'
        main.append(f'<article id="{name}" data-title="{title}"{" hidden" if i else ""}>{body}<nav class="ends" aria-label="Next and previous page">{ends}</nav></article>')

    def asset(path):
        text = (DOCS / path).read_text()
        return re.sub(r"<metadata>.*?</metadata>", "", text, flags=re.S)

    out = (SITE / "template.html").read_text()
    for key, value in {"{{nav}}": "".join(nav), "{{main}}": "\n".join(main), "{{logo}}": asset("brand/lockup-on-dark.svg")}.items():
        out = out.replace(key, value)
    target = Path(sys.argv[1]) if len(sys.argv) > 1 else SITE / "index.html"
    target.write_text(out)
    print(f"{target}: {len(pages)} pages, {len(out) // 1024} KB")


build()
