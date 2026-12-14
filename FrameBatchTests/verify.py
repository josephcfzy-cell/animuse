#!/usr/bin/env python3
"""Host CLI tests with independent picture, archive and receipt readback."""
import io
import json
from pathlib import Path
import subprocess
import sys
import zipfile
from uuid import uuid4
from xml.etree import ElementTree as ET
from PIL import Image

binary = Path(sys.argv[1]).resolve()
fixture = Path(sys.argv[2]).read_bytes()
root = Path(sys.argv[3]).resolve()
root.mkdir(parents=True, exist_ok=True)
assert not any(root.iterdir())
raw, archive = root / "Transfer.animuse", root / "Artwork.animuse-pack"
raw.write_bytes(fixture)
with zipfile.ZipFile(archive, "w", compression=zipfile.ZIP_STORED) as z:
    z.writestr("project.json", fixture)
manifest = root / "Image-Jobs.json"
jobs = [
    {"source": raw.name, "format": "svg", "frame": 12},
    {"source": archive.name, "format": "svg", "frame": 12},
    {"source": archive.name, "format": "tiff", "first": 11, "last": 13, "transparent": True},
    {"source": raw.name, "format": "svg", "first": 11, "last": 13, "split": True, "loose": True},
    {"source": archive.name, "format": "jpg", "frame": 12, "scale": 0.5, "quality": 80},
]
manifest.write_text(json.dumps({"version": 1, "jobs": jobs}, indent=2) + "\n")
count = 0

def check(value, reason):
    global count
    if not value:
        raise AssertionError(reason)
    count += 1

def execute(folder, args, status=0):
    cmd = [str(binary), "--output", str(folder), *map(str, args)]
    result = subprocess.run(cmd, capture_output=True, text=True, check=False, timeout=35)
    check(result.returncode == status, (status, result.returncode, result.stderr, result.stdout))
    return [json.loads(x) for x in result.stdout.splitlines()]

request = ["--manifest", manifest]
dest = root / "Rendered"
preview = execute(dest, request + ["--dry-run"])
check(not dest.exists(), "no preflight writes")
check([r["images"] for r in preview] == [1, 1, 3, 6, 1], "per-job plans")
check(all(r["mode"] == "preflight" and r["ok"] for r in preview), "preflight receipts")
results = execute(dest, request)
check([r["output"] for r in results] == [r["output"] for r in preview], "matching destinations")
produced = [dest / r["output"] for r in results]
raw_svg, pack_svg = [p.read_bytes() for p in produced[:2]]
check(raw_svg == pack_svg, "pack reproduces exact static render")
node = ET.fromstring(pack_svg)
check(node.attrib["data-frame"] == "12", "actual standalone frame 12")
check(not node.findall(".//{*}script"), "script-free output")
with zipfile.ZipFile(produced[2]) as z:
    check(z.testzip() is None, "ZIP CRC")
    check(z.namelist() == ["frame_00011.tiff", "frame_00012.tiff", "frame_00013.tiff"], "inclusive frames")
    rendered = [z.read(n) for n in z.namelist()]
check(len(set(rendered)) == 3, "pose actually changes")
for blob in rendered:
    img = Image.open(io.BytesIO(blob)).convert("RGBA")
    check(img.size == (161, 97), "authored dimensions")
    check(img.getpixel((10,26)) == (0,0,0,0), "straight alpha")
    check(img.getpixel((48,30)) == (242,32,65,255), "bone translation")
    check(img.getpixel((102,30)) == (0,183,232,255) and img.getpixel((80,30))[3] == 0, "stencil")
paths = sorted(p.relative_to(produced[3]).as_posix() for p in produced[3].rglob("*.svg"))
check(paths == [f"{key}/frame_{i:05}.svg" for key in ("01-Red","02-Ribbon") for i in range(11,14)], "six comp images")
for path in paths:
    node = ET.fromstring((produced[3] / path).read_bytes())
    check(node.attrib["data-frame"] == str(int(Path(path).stem.split("_")[-1])), "comp pose")
jpeg = Image.open(produced[4])
check(jpeg.size == (80,48) and jpeg.format == "JPEG", "independent downscaled JPEG decode")

def readback():
    return [p.read_bytes() if p.is_file() else [p.joinpath(x).read_bytes() for x in paths] for p in produced]

before = readback()
check(all(not r["ok"] for r in execute(dest, request, 1)), "refuse overwrites")
check(before == readback(), "outputs unchanged")
direct = execute(root / "Direct", ["--frame", "12", archive])[0]
check((root / "Direct" / direct["output"]).read_bytes() == pack_svg, "positional pack input")
bad = root / "Negative.json"
for version in (True, 2):
    bad.write_text(json.dumps({"version": version, "jobs": jobs}))
    execute(root / "Invalid", ["--manifest", bad], 2)
    check(not (root / "Invalid").exists(), "invalid schema does not create folder")
for change in ({"source": "../Transfer.animuse"}, {"source": "/Transfer.animuse"}, {"output": "other"},
               {"frame": -1}, {"quality": 101}, {"last": 14}, {"loose": True}, {"scale": 0.5}):
    bad.write_text(json.dumps({"version": 1, "jobs": [{**jobs[0], **change}]}))
    execute(root / "Invalid", ["--manifest", bad], 2)
    check(not (root / "Invalid").exists(), "invalid recipe writes nothing")
alias = root / "Alias.animuse-pack"
alias.symlink_to(archive.name)
invalid = root / "Unreadable.animuse"
invalid.write_text("{}")
bad.write_text(json.dumps({"version": 1, "jobs": [
    {"source": f.name, "format": "svg", "frame": 12} for f in (alias, invalid, raw)
]}))
mixed = execute(root / "Mixed", ["--manifest", bad], 1)
check([r["ok"] for r in mixed] == [False, False, True], "bad local sources fail individually")
check(len(list((root / "Mixed").iterdir())) == 1, "bad jobs publish nothing")
for temp in (alias, invalid, bad):
    temp.unlink()
check(raw.read_bytes() == fixture, "source never altered")
# 1000 * 1001 / 24000 is exactly the 1001st 24-fps sample.
project = json.loads(fixture)
keys = [{"id":str(uuid4()),"time":0,"value":0,"easing":"linear"},
        {"id":str(uuid4()),"time":50,"value":100,"easing":"linear"}]
project["layers"][0]["anim"]["x"]["keys"] = keys
integer, fractional = root / "Clock-24.animuse", root / "Clock-24000-1001.animuse"
integer.write_text(json.dumps(project))
project["frameRateDenominator"] = 1001
project["version"] = 2
fractional.write_text(json.dumps(project))
compare = execute(root / "Clock", ["--frame", 1000, fractional, integer])
ref_row = execute(root / "Clock-Reference", ["--frame", 1001, integer])[0]
check(compare[0]["frameClock"] == "24000/1001" and abs(compare[0]["fps"] - 24000/1001) < 1e-12,
      "rational clock persisted in program receipts")
has, wrong = [ET.parse(root / "Clock" / row["output"]).getroot() for row in compare]
ref = ET.parse(root / "Clock-Reference" / ref_row["output"]).getroot()
check(has.attrib["data-frame"] == "1000" and has.attrib["data-fps"] == "24000/1001",
      "original frame index plus true clock in SVG")
def artwork(el):
    return b"".join(ET.tostring(child) for child in el)
check(artwork(has) == artwork(ref) and artwork(has) != artwork(wrong),
      "the exported animation follows rational time, not the label")

(root / "Preflight.json").write_text(json.dumps(preview, indent=2) + "\n")
(root / "Result.json").write_text(json.dumps(results, indent=2) + "\n")
print(f"PASS image manifest: {count} assertions; five jobs, twelve decoded images; per-comp split, real stencil/alpha, no preflight writes, package equality and no overwrite.")

print("PASS rational frame 1000 @ 24000/1001 is visually identical to 1001 @ 24 but not 1000 @ 24.")
