"""Independent ZIP+JSON and raster oracle. Export only our generated study
and scalar course measurements, never the course artwork or derivatives."""
from bisect import bisect_right
import json
import os
from hashlib import sha256
from math import isclose
from pathlib import Path

from course_extract import DOCUMENTS
from rail_proof import layers, read


def compare_channel(source, overlay, bone, dx):
    a = source["layers"][0]["skeleton"]["bones"][bone]["anim_pos"]
    b = overlay["layers"][0]["skeleton"]["bones"][bone]["anim_pos"]
    settings = source["project_data"]
    assert a["when"][0] == 0
    end = settings["end_frame"]
    frames = b["when"]
    assert frames == sorted(set(frames)) and frames[:2] == [0, 1] and frames[-1] == end
    assert len(b["val"]) == len(frames) == len(b["interp"])
    assert all(key["im"] == 1 for key in b["interp"][1:])
    for frame in range(1, end + 1):
        left = bisect_right(frames, frame) - 1
        right = min(left + 1, len(frames) - 1)
        t = (frame - frames[left]) / (frames[right] - frames[left]) if left != right else 0
        x = b["val"][left]["x"] * (1 - t) + b["val"][right]["x"] * t
        y = b["val"][left]["y"] * (1 - t) + b["val"][right]["y"] * t
        expected = dx * (frame - 1) / (end - 1) / (settings["height"] / 2)
        assert isclose(x - a["val"][0]["x"], expected, abs_tol=1e-9)
        assert isclose(y, a["val"][0]["y"], abs_tol=1e-9)
    for field in ("val", "when", "interp"):
        assert a[field][0] == b[field][0]
        del a[field], b[field]
    assert source == overlay


def rig_writeback(source, output, target, subset, parent_rows):
    """Parse independent native paths and apply the *expected* value tokens
    to the original UTF-8 stream. Every other byte, including whitespace,
    hidden metadata and very long unrecognised numbers, must compare equal."""
    from zipfile import ZipFile
    def unpack(file):
        with ZipFile(file) as z:
            assert z.testzip() is None
            return z.read("Project.mohoproj").decode("utf-8")
    raw = unpack(source)
    doc = json.loads(raw)
    def search(node, path=()):
        for i, child in enumerate(node.get("layers", [])):
            key = path + ("layers", i)
            if child.get("type") == "MeshLayer" and child.get("name") == target:
                yield key
            yield from search(child, key)
    path, = search(doc)
    expected = {path + ("flexi_bone_subset",): subset}
    expected.update({path + ("mesh", "points", i, "parent"): v for i, v in parent_rows.items()})
    prefixes = {k[:i] for k in expected for i in range(len(k))}
    decoder = json.JSONDecoder()
    spans = []
    def space(i):
        while raw[i].isspace():
            i += 1
        return i
    def scan(i, scope):
        i = space(i)
        if scope not in prefixes:
            old, end = decoder.raw_decode(raw, i)
            if scope in expected:
                assert old != expected[scope], (scope, old)
                spans.append((i, end, json.dumps(expected[scope], separators=(",", ":"))))
            return end
        obj = raw[i] == "{"
        assert obj or raw[i] == "["
        i, n = space(i + 1), 0
        while raw[i] not in "}]":
            key = n
            if obj:
                key, i = decoder.raw_decode(raw, i)
                i = space(i)
                assert raw[i] == ":"
                i += 1
            i = space(scan(i, scope + (key,)))
            if raw[i] == ",":
                i = space(i + 1)
            n += 1
        return i + 1
    scan(0, ())
    assert len(spans) == len(expected)
    preserved = len(raw.encode())
    for start, end, replacement in reversed(spans):
        preserved -= len(raw[start:end].encode())
        raw = raw[:start] + replacement + raw[end:]
    assert unpack(output) == raw
    print("PASS W06 native writeback", source.name, len(parent_rows), "parent(s) + flexi_bone_subset only;",
          preserved, "other JSON bytes identical")
    return dict(source=source.name, changedParents=len(parent_rows), subsetChanged=True,
                untouchedJSONBytes=preserved, nonTargetByteExact=True, desktopAppTested=False)


def verify(work):
    receipt = rig_writeback(work/"Relay.moho", work/"RelayBound.moho", "扇片", "0", {0:1, 1:1, 2:1, 3:1, 13:-1})
    native = json.loads((work/"RelayBound.receipt.json").read_text())
    assert native["changedValues"] == 6 and native["preservedJSONBytes"] == receipt["untouchedJSONBytes"]
    assert native["verifiedInDesktopMoho"] is False
    original = read(work / "Relay.moho")
    mesh = original["layers"][0]["layers"][0]
    assert mesh["flexi_bone_subset"] == "1"
    assert mesh["parent_bone"] == -1
    expected = [0] * 4 + [-2] * 4 + [-1] * 4 + [-1, 0, 0, -1]
    assert [p["parent"] for p in mesh["mesh"]["points"]] == expected
    compare_channel(original, read(work / "RelayEdit.moho"), 0, 46)
    print("PASS Relay raw native point parent indices, isolated Flexi set, only one bone channel changed")
    root = os.getenv("MOHO_COURSE_FIXTURES")
    if not root:
        return
    result = []
    for name, bone in [("Kusi", 26), ("combi", 1)]:
        path = Path(root) / (name + ".moho")
        digest = sha256(path.read_bytes()).hexdigest()
        assert (path.stat().st_size, digest) == DOCUMENTS[path.name]
        if name == "Kusi":
            rebind = rig_writeback(path, work/"Private-Kusi-rebind.moho", "hand 1", "25|26", {12:24, 11:-1})
        else:
            rebind = rig_writeback(path, work/"Private-combi-rebind.moho", "combi", "2|0", {266:4, 267:-1})
        original = read(path)
        clean = read(work / ("Private-" + name + "-clean.moho"))
        overlay = read(work / ("Private-" + name + "-overlay.moho"))
        src = {x["uuid"].lower(): x for x in layers(original) if x["type"] == "MeshLayer"}
        checked, mapped, explicit, flexible, free, named = 0, 0, 0, 0, 0, 0
        source_anchors, distinct_layers = 0, set()

        def signature(p):
            v = p["position"]["val"][0]
            return round(v["x"], 6), round(v["y"], 6), p["parent"]

        for layer in layers(clean):
            if layer["type"] != "MeshLayer":
                continue
            reference = src[layer["uuid"].lower()]
            subset = reference["flexi_bone_subset"]
            assert subset == layer["flexi_bone_subset"], name
            named += bool(subset)
            mesh = reference["mesh"]
            signatures = set(map(signature, mesh["points"]))
            # Each of the two pinned fixtures has unique setup tuples
            # within a layer. Check coverage in BOTH directions. Duplicate
            # drawings may legitimately repeat one shared source anchor.
            assert len(signatures) == len(mesh["points"])
            source_anchors += len(signatures)
            assert layer["uuid"].lower() not in distinct_layers
            distinct_layers.add(layer["uuid"].lower())
            assert signatures == set(map(signature, layer["mesh"]["points"])), (name, "lost source anchor")
            for p in layer["mesh"]["points"]:
                assert signature(p) in signatures, (name, "position or binding mismatch")
                mapped += 1
                explicit += p["parent"] >= 0
                flexible += p["parent"] == -2
                free += p["parent"] == -1
            checked += 1
        assert checked == (12 if name == "Kusi" else 1) and explicit and flexible and named
        assert source_anchors == (329 if name == "Kusi" else 275)
        compare_channel(original, overlay, bone, 48)
        result.append(dict(source=name, sha256=digest, vectorLayers=checked, namedSubsets=named,
                           uniqueSourceAnchors=source_anchors, outputAnchors=mapped, explicit=explicit, flexible=flexible,
                           unbound=free, setupPositionAndParentVerified=True, nonTargetFieldsEqual=True,
                           editedFrames=240, bindingWriteback=rebind, desktopAppTested=False))
        print("PASS", name, "all", source_anchors, "source setup positions + parents covered by", mapped, "output anchors:",
              explicit, "pinned,", flexible, "flexible;", named, "named subsets; single-channel edit preserved other JSON")
    qa = os.getenv("MOHO_QA")
    if qa:
        folder = Path(qa)
        folder.mkdir(exist_ok=True, parents=True)
        (folder / "Course-PointRig.json").write_text(json.dumps(result, indent=2) + "\n")


def pixels(work, render, Image):
    def frames(stem):
        path = work / (stem + ".html")
        _, svg, _ = render.extract(path)
        return dict(render.frames(path, svg, 480, 270, 1, range(24)))

    original, reopened, revised = [frames(s) for s in ("RelaySource", "Relay", "RelayEdit")]
    authored, rebound = frames("RelayAuthored"), frames("RelayBound")
    assert authored == rebound and len(rebound) == len(set(rebound.values())) == 24
    assert sum(original[f] != rebound[f] for f in range(24)) == 23
    witness = Image.new("RGB", (960, 810))
    for f, pixels in rebound.items():
        view = Image.frombytes("RGBA", (480, 270), pixels, "raw", "BGRA").convert("RGB")
        if f in (0, 12, 23):
            y = (0, 12, 23).index(f) * 270
            source = Image.frombytes("RGBA", (480, 270), reopened[f], "raw", "BGRA").convert("RGB")
            witness.paste(source, (0, y))
            witness.paste(view, (480, y))
        assert view.getpixel((350 + 4*f + 10, 190)) == (39, 229, 188)
        assert view.getpixel((216, 41)) == (92, 136, 254)
        if f < 14:
            assert view.getpixel((49, 45 - 3*f)) == (237, 70, 109)
    witness.save(work / "RelayBound.png")
    print("PASS W06 edited rig: 24/24 authored vs reopened pixel-exact; changed 23/24 from original, 62 explicit RGB probes")
    assert len(original) == len(set(original.values())) == 24
    assert original == reopened and len(revised) == 24
    strip = Image.new("RGB", (960, 810))
    for frame in range(24):
        for column, (take, speed) in enumerate(((reopened, 4), (revised, 2))):
            image = Image.frombytes("RGBA", (480, 270), take[frame], "raw", "BGRA").convert("RGB")
            for x, y, rgb in [(36 + frame * speed, 34, (237, 70, 109)),
                              (350, 181 - 3 * frame, (39, 229, 188)),
                              (210, 34, (92, 136, 254))]:
                assert image.getpixel((x + 1, y + 1)) == rgb, (frame, column, x, y)
                assert image.getpixel((x + 34, y + 30)) == rgb
                assert image.getpixel((x - 1, y + 12)) != rgb
                assert image.getpixel((x + 36, y + 12)) != rgb
            if frame in (0, 12, 23):
                strip.paste(image, (column * 480, (0, 12, 23).index(frame) * 270))
        assert (reopened[frame] == revised[frame]) == (frame == 0)
    strip.save(work / "Relay.png")
    print("PASS Relay: 24 exact imported-vs-authored frames; edited overlay changed 23/24, 576 RGB boundary checks")
