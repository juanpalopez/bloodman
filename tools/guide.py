"""Writes the documentation into agent/pages.blood, for bloodman guide. Run it after a change in docs/.
usage: python3 tools/guide.py    (a unit test says when it is needed)"""
import pathlib

# In the order of the list. Left out: how Bloodman compares, and the page for Blood developers.
TOPICS = "operate commands containers sandboxes agents build files compose docker kubernetes oci mac install how-it-works security troubleshooting".split()
root = pathlib.Path(__file__).resolve().parent.parent
out = ["/// The pages of docs/, for `bloodman guide`. Written by tools/guide.py: change the pages, not this file.", "namespace bloodman", "",
       'pub const TOPICS: str = "' + " ".join(TOPICS) + '"', "", "/// The page of docs/ with this name, as it is there.", "pub fn page_of(topic: str) -> str {", "    match topic {"]
for t in TOPICS:
    text = (root / "docs" / f"{t}.md").read_text()
    lines = text.replace("\\", "\\\\").replace("$", "$$").replace('"""', '\\"\\"\\"').split("\n")
    out.append(f'        "{t}" => """')
    out += [("            " + l) if l else "" for l in lines]
    out.append('            """,')
out += ['        _ => "",', "    }", "}", ""]
(root / "agent" / "pages.blood").write_text("\n".join(out))
