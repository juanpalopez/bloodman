"""Compares two images of a registry: what they say about themselves, and every file of every layer.
usage: images.py REGISTRY BASE-IMAGE FIRST SECOND   (names in the registry; the layers of BASE are left out)"""
import gzip, hashlib, io, json, sys, tarfile, urllib.request

registry, base, first, second = sys.argv[1:5]
TYPES = ", ".join(["application/vnd.oci.image.index.v1+json", "application/vnd.oci.image.manifest.v1+json",
                   "application/vnd.docker.distribution.manifest.v2+json", "application/vnd.docker.distribution.manifest.list.v2+json"])


def get(path):
    request = urllib.request.Request(f"http://{registry}/v2/{path}", headers={"Accept": TYPES})
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    return opener.open(request, timeout=20).read()


def load(name):
    manifest = json.loads(get(f"{name}/manifests/latest"))
    if "manifests" in manifest:
        real = [m for m in manifest["manifests"] if m.get("platform", {}).get("os") != "unknown"]
        manifest = json.loads(get(f"{name}/manifests/{real[0]['digest']}"))
    raw = get(f"{name}/blobs/{manifest['config']['digest']}")
    assert "sha256:" + hashlib.sha256(raw).hexdigest() == manifest["config"]["digest"], "the config has another digest"
    config = json.loads(raw)
    layers = []
    for layer, diff in zip(manifest["layers"], config["rootfs"]["diff_ids"], strict=True):
        packed = get(f"{name}/blobs/{layer['digest']}")
        assert len(packed) == layer["size"], "a layer has another size"
        assert "sha256:" + hashlib.sha256(packed).hexdigest() == layer["digest"], "a layer has another digest"
        plain = gzip.decompress(packed)
        assert "sha256:" + hashlib.sha256(plain).hexdigest() == diff, "a layer has another digest inside"
        layers.append((diff, plain))
    steps = [h for h in config.get("history", []) if not h.get("empty_layer")]
    assert not steps or len(steps) == len(layers), "the history has another number of layers"
    return config, layers


def files(plain):
    out, links = {}, {}
    for m in tarfile.open(fileobj=io.BytesIO(plain)):
        name = m.name.strip("/").removeprefix("./")
        kind = {"5": "dir", "0": "file", "1": "file", "2": "link", "3": "chr", "4": "blk", "6": "fifo"}.get(m.type.decode(), m.type.decode())
        if m.type == b"1":
            out[name] = out[m.linkname.strip("/")]
            links[name] = m.linkname.strip("/")
            continue
        entry = [kind, oct(m.mode & 0o7777), m.uid, m.gid]
        if m.type == b"0":
            entry += [m.size, hashlib.sha256(tar_read(plain, m)).hexdigest()[:12]]
        if m.type == b"2":
            entry.append(m.linkname)
        if name.split("/")[-1].startswith(".wh."):
            entry = ["gone"]
        # A time of today is the time of the build.
        elif m.mtime < 1700000000:
            entry.append(int(m.mtime))
        entry += sorted((k, v) for k, v in m.pax_headers.items() if k.startswith("SCHILY.xattr"))
        out[name] = entry
    return out


def tar_read(plain, m):
    return plain[m.offset_data:m.offset_data + m.size]


def spread(found, lower):
    """Says "nothing of the layers below is in this directory" name by name, as Docker does."""
    for name in [n for n in found if n.endswith("/.wh..wh..opq")]:
        del found[name]
        place = name[:-len(".wh..wh..opq")]
        for old in lower:
            if old.startswith(place) and "/" not in old[len(place):] and old not in found:
                found[place + ".wh." + old[len(place):]] = ["gone"]


skip = {d for d, _ in load(base)[1]} if base != "-" else set()
sides = []
for name in (first, second):
    config, layers = load(name)
    own = config.get("config", {})
    about = {k: v for k, v in own.items() if v not in (None, "", [], {}, False)}
    about.pop("ArgsEscaped", None)
    about["Env"] = sorted(about.get("Env", []))
    about["platform"] = config["os"], config["architecture"]
    shown = [f"{k} = {json.dumps(v, sort_keys=True)}" for k, v in sorted(about.items())]
    number = 0
    lower = set()
    for diff, plain in layers:
        found = files(plain)
        spread(found, lower)
        gone = [k.replace(".wh.", "", 1) for k in found if k.split("/")[-1].startswith(".wh.")]
        lower = {k for k in lower if not any(k == g or k.startswith(g + "/") for g in gone)} | {k for k, v in found.items() if v != ["gone"]}
        if diff in skip or not found:
            continue
        number += 1
        shown += [(f"layer {number}: {k}", v) for k, v in sorted(found.items())]
    sides.append(shown)
# When builds share what Docker was sent, it can lose the time of a directory. Then that is not compared.
timed = [{line[0] for line in side if len(line) == 2 and line[1][0] == "dir" and isinstance(line[1][-1], int) and len(line[1]) > 4} for side in sides]
sides = [[line if isinstance(line, str) else f"{line[0]} {line[1][:4] if line[1][0] == 'dir' and line[0] not in timed[0] else line[1]}" for line in side] for side in sides]
if sides[0] == sides[1]:
    print("same")
else:
    for line in sides[0]:
        if line not in sides[1]:
            print("  <", line)
    for line in sides[1]:
        if line not in sides[0]:
            print("  >", line)
