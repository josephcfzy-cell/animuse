"""Independent ZIP/JSON checks. Never runs code or opens paths from an input document."""
from pathlib import Path
from zipfile import ZipFile, ZIP_DEFLATED, ZIP_STORED
from copy import deepcopy
from math import isclose
import json, os, struct, subprocess, sys, shutil, warnings

work, exe = map(Path, sys.argv[1:])
work.mkdir(parents=True, exist_ok=True)
target = "Project.mohoproj"


def channel(values, frames=None, kind="Val"):
    return {"type": kind, "when": frames or [0], "val": values}


def xy(x, y):
    return dict(x=x, y=y)


points = [{"position": channel([xy(*v)], kind="Vec2")} for v in ((0, 1), (-1, -1), (1, -1))]
curve = {"closed": True, "num_points": 3, "points": [{"point": i} for i in range(3)]}
fill = dict(r=188/255, g=0, b=0.4, a=1)
shape = {"has_fill": True, "has_outline": True, "style": {
    "fill_color": channel([fill], kind="Color"), "line_width": 0.01},
    "edges": {"curve": [0, 0, 0], "segment": [0, 1, 2], "flag": [0, 0, 0]}}
mesh = {"points": points, "curves": [curve], "shapes": [shape]}
layer = {"type": "MeshLayer", "uuid": "00000000-0000-0000-0000-000000000001", "mesh": mesh,
         "layer_ref_path": "../../SECRET_SHOULD_NOT_ROUNDTRIP", "script": "SECRET_SHOULD_NOT_ROUNDTRIP",
         "transforms": {"translation": channel([xy(0, 0), xy(.5, .25), xy(.75, .5)], [0, 1, 12], "Vec3")},
         "layer_effects": {"alpha": channel([.5])}}
doc = {"mime_type": "application/x-vnd.lm_mohodoc", "version": 1045, "major_version": 1,
       "project_data": {"width": 400, "height": 200, "start_frame": 1, "end_frame": 24, "fps": 24.0}, "layers": [layer]}
payload = json.dumps(doc).encode()
(work / "fixture.mohoproj").write_bytes(payload)
with ZipFile(work / "fixture.moho", "w", ZIP_DEFLATED) as z:
    z.writestr(target, payload)
    z.writestr("../SECRET_SHOULD_NOT_ROUNDTRIP", b"unused")
    z.writestr("preview.jpg", b"ignored")
    z.comment = b"valid comment"


def reject(name, data, ext="moho"):
    (work / ("bad-" + name + "." + ext)).write_bytes(data)


archive = (work / "fixture.moho").read_bytes()
reject("trunc", archive[:-1])
reject("skip", b"PK")
reject("slice", b"PK" + b"x"*64)
reject("large-json", b" " * (16*1024*1024+1), "mohoproj")
reject("wrongext", archive, "anme")
reject("deep", b"["*1000 + b"]"*1000, "mohoproj")
central = archive.index(b"PK\x01\x02")
for name, offsets, num in (
        ("crc", [14, central+16], 0), ("bomb", [22, central+24], 16*1024*1024+1),
        ("tiny-output", [22, central+24], 12), ("size", [18, central+20], 0xFFFFFFFF),
        ("offset", [central + 42], 0x80000000)):
    b = bytearray(archive)
    for off in offsets:
        struct.pack_into("<I", b, off, num)
    reject(name, b)
for name, lo, hi in (("encrypt", 6, 8), ("method", 8, 10), ("localname", 30, None)):
    b = bytearray(archive)
    b[lo] ^= 1
    if hi is not None:
        b[central + hi] ^= 1
    reject(name, b)
for name, names in (("dupe", [target, target]), ("path", ["../" + target]), ("empty", [])):
    with warnings.catch_warnings():
        warnings.simplefilter("ignore", UserWarning)
        with ZipFile(work / ("bad-"+name+".moho"), "w", ZIP_STORED) as z:
            for n in names:
                z.writestr(n, payload)
for k in ("mime", "point", "cycle", "keys", "repeat", "duration", "none", "unsupported"):
    case = deepcopy(doc)
    l = case["layers"][0]
    if k == "mime":
        case["mime_type"] = "not-moho"
    if k == "point":
        l["mesh"]["curves"][0]["points"][0]["point"] = 100
    if k == "cycle":
        l.update(type="BoneLayer", skeleton={"bones": [{"parent": 0, "length": 1}]})
    if k == "keys":
        l["transforms"]["translation"]["when"] = [0, 99, 1]
    if k == "repeat":
        case["layers"].append(l)
    if k == "duration":
        case["project_data"]["end_frame"] = 24 * 600 + 1
    if k == "none":
        case["layers"] = []
    if k == "unsupported":
        l["type"] = "ImageLayer"
    reject(k, json.dumps(case).encode(), "mohoproj")

# The new rail and paint/ink channels must not bypass cycle/time checks.
for bad in ("self","loop","following","tint","pressure","reveal"):
    case = deepcopy(doc)
    l = case["layers"][0]
    m = l["mesh"]
    if bad == "self": l.update(follow_layer_uuid=l["uuid"],follow_curve=0)
    if bad in ("loop","following"):
        other = deepcopy(l)
        other["uuid"] = "00000000-0000-0000-0000-000000000002"
        l.update(follow_layer_uuid=other["uuid"],follow_curve=0)
        if bad == "loop": other.update(follow_layer_uuid=l["uuid"], follow_curve=0)
        if bad == "following": l["transforms"]["following"] = channel([0,1],[1,1])
        case["layers"].append(other)
    if bad == "tint": m["shapes"][0]["style"]["fill_color"] = channel([fill,dict(r=2,g=0,b=0,a=1)],[0,12],"Color")
    if bad == "pressure": m["points"][0]["width"] = channel([1,2],[0])
    if bad == "reveal": m["curves"][0]["end_percent"] = channel([1,2],[10,1])
    reject("rail-"+bad,json.dumps(case).encode(),"mohoproj")

# Adversarial channel actions must not bypass main-timeline validation.
for bad in ("name","kind","duplicate","frames","large","shape","limits"):
    case = deepcopy(doc)
    l = case["layers"][0]
    ch = l["transforms"]["translation"]
    item = {"name":"Step","pose":deepcopy(ch)}
    ch["actions"] = [item]
    if bad == "name": item["name"] = "Step\n2"
    if bad == "kind": item["pose"]["type"] = "Val"
    if bad == "duplicate": ch["actions"].append(deepcopy(item))
    if bad == "frames": item["pose"]["when"][1] = 12
    if bad == "large": item["pose"]["when"][2] = 129000
    if bad == "shape": item["pose"]["val"][0].pop("x")
    if bad == "limits": case["layers"] = [{"type":"BoneLayer","layers":[l],
        "skeleton":{"bones":[{"length":1,"constraints":True,"min_constraint":2,"max_constraint":1}]}}]
    reject("action-"+bad,json.dumps(case).encode(),"mohoproj")

import switch_proof
import overlay_proof
switch_proof.fixtures(work, doc)
subprocess.run([str(exe), str(work)], check=True)

with ZipFile(work / "HelioResources.moho") as original, ZipFile(work / "HelioResourcesEdited.moho") as edited:
    name = "Assets/nested/image.png"
    assert original.read(name) == edited.read(name) == bytes((0, 32, 64, 128, 255))
    assert original.getinfo(name).CRC == edited.getinfo(name).CRC
    assert "preview.jpg" in original.namelist() and "preview.jpg" not in edited.namelist()
    assert edited.testzip() is None
print("PASS native resource member and CRC preserved in edited Moho package")


# Verify actual .moho bytes independently of Animuse's reader. The main
# document stays 600 s at 24 fps while this ordinary action is 120 s + 1 frame.
with ZipFile(work / "LongOrdinary.moho") as z:
    assert z.testzip() is None
    long_action = json.loads(z.read(target))
settings = long_action["project_data"]
assert (settings["start_frame"], settings["end_frame"], settings["fps"]) == (1, 14400, 24)
mover = next(item for item in long_action["layers"] if item["name"] == "光点")
switcher = next(item for item in long_action["layers"] if item["type"] == "SwitchLayer")
move_action, = mover["transforms"]["translation"]["actions"]
switch_action, = switcher["switch_keys"]["actions"]
assert move_action["name"] == switch_action["name"] == "恒星动作"
assert move_action["pose"]["when"] == switch_action["pose"]["when"] == [0, 1, 2882]
assert isclose(move_action["pose"]["val"][-1]["x"], .36, abs_tol=1e-12)
assert switch_action["pose"]["val"] == ["暗", "暗", "亮"]
print("PASS raw .moho: independent 600 s main timeline and 120 s + 1 frame scalar/switch action, CRC and terminal keys")
switch_proof.verify(work)
overlay_proof.verify(work)
import rail_proof
rail_proof.verify(work)
import action_proof
action_proof.verify(work)
import point_rig_proof
point_rig_proof.verify(work)
import style_proof
style_proof.verify(work)

with ZipFile(work / "PaperFlight.moho") as z:
    assert z.namelist() == [target] and z.testzip() is None
    out = json.loads(z.read(target))
with ZipFile(work / "PaperFlight.animuse-pack") as z:
    assert z.namelist() == ["project.json"] and z.testzip() is None
    pack = json.loads(z.read("project.json"))
assert out["mime_type"] == doc["mime_type"] and out["version"] == 1040
assert pack["canvasWidth"] == 960 and pack["canvasHeight"] == 540 and len(pack["layers"]) == 6
assert out["project_data"]["end_frame"] == 96
assert out["animated_values"]["timeline_markers"]["when"] == [-1_000_000, 1, 49, 73]
group = out["layers"][2]
assert group["type"] == "GroupLayer" and len(group["layers"]) == 2
assert group["uuid"] not in out["layercomps"][0]["layer_ids"]
move = group["transforms"]["translation"]
assert move["when"] == [0, 1, 25, 49, 73, 96]
assert isclose(move["val"][3]["x"], 1.0) and isclose(move["val"][3]["y"], -4/270)
wing = group["layers"][1]["mesh"]["points"][0]["position"]
assert wing["when"] == [0, 1, 25, 49, 73, 96]
assert isclose(wing["val"][3]["x"], (130-480)/270) and isclose(wing["val"][3]["y"], (270-118)/270)
assert len(pack["layers"][4]["pointAnimation"]["keys"]) == 5


def validate(rows):
    n = 0
    for row in rows:
        if "layers" in row:
            n += validate(row["layers"])
            continue
        m = row["mesh"]
        for j, c in enumerate(m["curves"]):
            assert c["num_points"] == len(c["points"])
            for i, cp in enumerate(c["points"]):
                p = m["points"][cp["point"]]
                assert dict(curve=j, curve_points=i) in p["curves"]
                pos = p["position"]
                assert len(pos["when"]) == len(pos["val"]) == len(pos["interp"])
                assert sorted(set(pos["when"])) == pos["when"]
        for s in m["shapes"]:
            edges = s["edges"]
            assert len(edges["curve"]) == len(edges["segment"]) == len(edges["flag"])
            for index, seg in zip(edges["curve"], edges["segment"]):
                c = m["curves"][index]
                assert 0 <= seg < c["num_points"] - int(not c["closed"])
            n += 1
    return n


assert validate(out["layers"]) == 45
print("PASS independent Python ZIP CRC, frame mapping, normalized coordinates, mesh links, native point keys")
if os.getenv("MOHO_PIXELS") == "1":
    from PIL import Image
    sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Examples" / "Cinema"))
    import render
    overlay_proof.pixels(work, render, Image)
    switch_proof.pixels(work, render, Image)
    action_proof.pixels(work, render, Image)
    rail_proof.pixels(work,render,Image)
    point_rig_proof.pixels(work,render,Image)
    style_proof.pixels(work,render)
    path = work / "PaperFlight.html"
    _, svg, data = render.extract(path)
    frames = dict(render.frames(path, svg, 960, 540, 1, [0, 48, 95]))
    xs = []
    for i, raw in frames.items():
        image = Image.frombytes("RGBA", (960, 540), raw, "raw", "BGRA")
        pixels = image.load()
        red = [(x,y) for x in range(960) for y in range(45, 285) if pixels[x,y][:3] == (219,63,50)]
        assert len(red) > 900, (i, len(red))
        xs.append(round(sum(x for x, _ in red) / len(red), 1))
        if i == 48:
            image.convert("RGB").save(work / "PaperFlight.png")
    assert 250 < xs[1] - xs[0] < 290 and 250 < xs[2] - xs[1] < 290, xs
    print("PASS Animuse HTML via Node/librsvg: red wing centroid in frames 1/49/96:", xs)
if os.getenv("MOHO_QA"):
    qa = Path(os.environ["MOHO_QA"])
    qa.mkdir(exist_ok=True, parents=True)
    for key in ("Reef","Orbit","Relay","RelayEdit","RelayBound","RelayAuthored","SlotSwap","SlotSwapTarget","LongTail","LongTailTarget"):
        for path in work.glob(key+".*"):
            shutil.copyfile(path,qa / path.name)
    for path in work.glob("Helio.*"):
        shutil.copyfile(path,qa / path.name)
    for ext in ("moho", "animuse-pack", "html", "png"):
        fish = work / ("Koi." + ext)
        if fish.exists():
            shutil.copyfile(fish, qa / fish.name)
        asset = work / ("PaperFlight." + ext)
        if asset.exists():
            shutil.copyfile(asset, qa / asset.name)
    for ext in ("moho", "animuse-pack", "html", "dat"):
        asset = work / ("SwitchStudy." + ext)
        if asset.exists():
            shutil.copyfile(asset, qa / asset.name)
