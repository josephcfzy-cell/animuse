"""Independent raw-source -> written-channel oracle. Never copies third-party art."""
from pathlib import Path
from zipfile import ZipFile
from copy import deepcopy
from hashlib import sha256
import json
import os

# Pinned examples from methynix/ANIMATION-STUDIO at 2f1ca027c77d9e7e883e095f660df8315bc45cb1.
# Obtain separately, see docs/MOHO-EXCHANGE.md. Not bundled or fetched at runtime.
SOURCES = {
    "ayman.moho": "b65c68879803ba577904bd3c39c6085b3f378a69410eb481bc410c6ab1fd7ed8",
    "ep01_scene1_redwater.moho": "d28948c285a82af2ce8adf4af0519e8e8f6230f5b7c646bef28bcbbd563db507",
    "ep02_sc01_open_loop_hook.moho": "6c00d0ec63635d8431729071c3acaea974c0d19309915fe5add01784ac0d686c"
}


def fixtures(work, base):
    def switch_doc():
        case = deepcopy(base)
        a = case["layers"][0]
        a["name"] = "A"
        b = deepcopy(a)
        b["name"] = "B"
        b["uuid"] = "00000000-0000-0000-0000-000000000002"
        case["project_data"].update(start_frame=5, end_frame=28)
        case["layers"] = [{"name": "test", "type": "SwitchLayer", "layers": [a, b],
                            "switch_data": "SECRET_SHOULD_NOT_ROUNDTRIP",
                            "switch_keys": {"type": "String", "when": [-10000, 0, 3, 11, 29],
                                             "val": ["ignored", "A", "B", "A", "B"]}}]
        return case
    sample = switch_doc()
    (work / "preroll.mohoproj").write_text(json.dumps(sample))
    for bad in ("unsorted", "target", "mismatch", "same", "kind", "nameless", "non-array"):
        case = switch_doc()
        group = case["layers"][0]
        keys = group["switch_keys"]
        if bad == "unsorted":
            keys["when"][3] = 2
        elif bad == "target":
            keys["val"][3] = "missing"
        elif bad == "mismatch":
            keys["val"].pop()
        elif bad == "same":
            group["layers"][0]["name"] = "B"
        elif bad == "kind":
            keys["type"] = "Val"
        elif bad == "nameless":
            keys["val"][3] = ""
        else:
            group["layers"] = True
        (work / ("bad-switch-" + bad + ".mohoproj")).write_text(json.dumps(case))
    if os.getenv("MOHO_SWITCH_FIXTURES"):
        for name, digest in SOURCES.items():
            path = Path(os.environ["MOHO_SWITCH_FIXTURES"]) / name
            assert path.stat().st_size < 2_000_000 and sha256(path.read_bytes()).hexdigest() == digest, name


def read(path, exported=False):
    with ZipFile(path) as z:
        if exported:
            assert z.namelist() == ["Project.mohoproj"] and z.testzip() is None
        return json.loads(z.read("Project.mohoproj"))


def groups(doc):
    def walk(layer):
        for l in layer.get("layers", []):
            if l["type"] == "SwitchLayer":
                yield l
            yield from walk(l)
    return {l["uuid"].lower(): l for l in walk(doc)}


def verify(work):
    doc = read(work / "SwitchStudy.moho", True)
    light, cels = doc["layers"]
    assert len(groups(doc)) == 2 and not light["frame_by_frame"] and cels["frame_by_frame"]
    assert [l["name"] for l in light["layers"]] == ["A", "O"]
    assert light["switch_keys"]["when"] == [0, 1, 5, 10, 15, 24]
    assert light["switch_keys"]["val"][1:] == list("OAAOA")
    assert cels["switch_keys"]["when"] == [0, 1, 7, 13, 19]
    assert cels["layers"][1]["mesh"]["shapes"] == []
    path = light["layers"][0]["mesh"]
    assert len(path["points"]) == 4
    assert all(k["smoothness"]["val"][0] > 0 for k in path["curves"][0]["points"])
    assert (work / "SwitchStudy.dat").read_text() == "MohoSwitch1\n1 O\n5 A\n10 A\n15 O\n24 A\n"
    print("PASS independent DAT bytes and raw native SwitchLayer structure, retained blank and 4 editable circle anchors")
    if not os.getenv("MOHO_SWITCH_FIXTURES"):
        return
    count = keys = choices = 0
    for name, digest in SOURCES.items():
        src = read(Path(os.environ["MOHO_SWITCH_FIXTURES"]) / name)
        dst = read(work / ("Round-" + name), True)
        left, right = groups(src), groups(dst)
        assert set(left) == set(right)
        settings = src["project_data"]
        assert settings["start_frame"] == 1 and settings["end_frame"] == dst["project_data"]["end_frame"]
        for uid, old in left.items():
            new = right[uid]
            old_keys, new_keys = old["switch_keys"], new["switch_keys"]
            assert [l["uuid"].lower() for l in old["layers"]] == [l["uuid"] for l in new["layers"]]
            assert new["switch_data"] == "" and new["switch_interpolation"] is False
            assert new_keys["type"] == "String"
            assert len(new_keys["val"]) == len(new_keys["when"]) == len(new_keys["interp"])
            assert list(zip(new_keys["when"][2:], new_keys["val"][2:])) == list(zip(old_keys["when"][1:],old_keys["val"][1:]))
            def expand(channel):
                events = dict(zip(channel["when"], channel["val"]))
                state = events[0]
                for frame in range(1, settings["end_frame"] + 1):
                    state = events.get(frame, state)
                    yield state
            expected, actual = list(expand(old_keys)), list(expand(new_keys))
            assert expected == actual
            count += 1
            keys += len(old_keys["when"])
            choices += len(actual)
        print("PASS raw-source oracle", name, digest)
    assert (count, keys, choices) == (4,104,1859)
    print("PASS 3 public archives, 4 switches, 104 source entries, 1,859 per-frame names independently matched; not desktop Moho")


def pixels(work, render, Image):
    def expand(file):
        path = work / file
        _, svg, _ = render.extract(path)
        return dict(render.frames(path, svg, 320, 180, 1, range(24)))
    a,b = expand("SwitchSource.html"),expand("SwitchStudy.html")
    assert len(a) == len(b) == 24
    for f in range(24):
        assert a[f] == b[f], ("readback pixel mismatch",f)
        im = Image.frombytes("RGBA", (320,180),b[f],"raw","BGRA")
        expected = (239,195,66) if f < 4 or 14 <= f <= 22 else (235,95,69)
        assert im.getpixel((85,90))[:3] == expected, (f,im.getpixel((85,90)))
        expected = [(112,215,204),(20,32,56),(192,155,251),(112,215,204)][f//6]
        assert im.getpixel((235,90))[:3] == expected, (f,im.getpixel((235,90)))
    print("PASS 24/24 source/round-trip frames bit-identical via Animuse HTML, Node and librsvg; both lamp colors separately checked")
