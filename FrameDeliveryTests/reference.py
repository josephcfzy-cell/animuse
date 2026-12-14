"""Independent XML, ZIP and Pillow decoding plus standalone process tests."""
import io
import json
import pathlib
import subprocess
import sys
import xml.etree.ElementTree as ET
import zipfile
from PIL import Image, ImageChops, ImageStat

proof = pathlib.Path(sys.argv[1])
cli = pathlib.Path(sys.argv[2]).resolve()
formats = ["svg", "jpg", "bmp", "tga", "tiff"]


def picture(data):
    im = Image.open(io.BytesIO(data))
    im.load()
    assert im.size == (161, 97)
    return im


def archive(path, expected):
    with zipfile.ZipFile(path) as z:
        assert z.testzip() is None
        assert z.namelist() == expected
        return [z.read(name) for name in expected]


def svg(data, frame):
    root = ET.fromstring(data)
    assert root.tag == "{http://www.w3.org/2000/svg}svg"
    assert root.attrib["data-frame"] == str(frame) and root.attrib["data-fps"] == "24"
    assert not root.findall(".//{*}script")
    assert b"SENSITIVE_SENTINEL" not in data and b"HIDDEN_SENTINEL" not in data
    ids = [el.attrib["id"] for el in root.iter() if "id" in el.attrib]
    assert len(set(ids)) == len(ids)
    assert root.findall(".//{*}mask") and root.find(".//{*}text").text == "</text><script>&"
    paths = root.findall(".//{*}path")
    assert any("C" in e.attrib["d"] for e in paths)
    assert sum(el.attrib["d"].count("Z") for el in paths if el.attrib.get("fill") == "#FFC714") > 8, "variable width must be output as filled paths"
    return paths


def names(fmt):
    return [f"frame_{n:05}.{fmt}" for n in range(11, 14)]


errors = []
for ext in formats:
    still = (proof / ("host." + ext)).read_bytes()
    frames = archive(proof / ("host." + ext + ".zip"), names(ext))
    assert still == frames[1] and len(set(frames)) == 3
    for i, blob in enumerate(frames, 11):
        if ext == "svg":
            svg(blob, i)
            continue
        im = picture(blob)
        assert im.format == {"jpg": "JPEG", "bmp": "BMP", "tiff": "TIFF", "tga": "TGA"}[ext]
        if ext in ("tga", "tiff"):
            assert im.getpixel((105, 23)) == (0, 0, 0, 0)
            assert im.getpixel((14, 20)) == (14+i, 40, 34, 255)
            for y in (0, 34, 96):
                for x in (2, 48, 59, 99, 110):
                    a = 255 if x < 48 else 128 if x < 100 else 0
                    channels = [(x+i) % 256, 2*y, (x+y) % 256]
                    want = tuple((v*a//255*255 + a//2)//a if a else 0 for v in channels) + (a,)
                    assert im.getpixel((x,y)) == want
        elif ext == "bmp":
            assert im.getpixel((105,23)) == (255,255,255)
            assert im.getpixel((14,20)) == (14+i,40,34)
            assert im.getpixel((68,34)) == tuple(v*128//255 + 127 for v in (68+i,68,102))
        else:
            assert im.getpixel((145,33)) == (255,255,255)
            assert all(x[1:3] == (1,1) for x in im.layer)
for q in (1,50,100):
    im = Image.open(proof / f"red{q}.jpg")
    assert im.size == (1,1) and im.getpixel((0,0))[0] > 220
assert picture((proof/"host.tga").read_bytes()).tobytes() == picture((proof/"host.tiff").read_bytes()).tobytes()
bmp,jpg = [picture((proof/("host."+ext)).read_bytes()) for ext in ("bmp","jpg")]
error = sum(ImageStat.Stat(ImageChops.difference(bmp,jpg)).mean)/3
assert error < 3, error
for num, data in enumerate(archive(proof/"tail.zip", [f"frame_{n:05}.svg" for n in range(1271,1274)]),1271):
    svg(data,num)
splits = [f"{group}/{name}" for group in ["01-Red", "02-Ribbon"] for name in names("svg")]
for name, data in zip(splits, archive(proof/"split.zip",splits)):
    assert (proof/"transfer.frames"/name).read_bytes() == data
    assert (b"Brush" in data) == ("Ribbon" in name)
print(f"PASS external: 5 stills, 5 three-frame archives, frames 1271-1273, split ZIP vs directory. JPEG vs BMP MAE {error:.3f}/255.")

def run(folder, args, status=0):
    result = subprocess.run([str(cli),"--output",str(proof/folder)] + list(map(str,args)),
                            check=False,capture_output=True,text=True)
    assert result.returncode == status, (result.returncode,result.stdout,result.stderr)
    return [json.loads(x) for x in result.stdout.splitlines()]


source = proof/"Transfer.animuse"
request = ["--format",",".join(formats),"--range","11:13",source,source]
receipts = run("batch",request)
assert len(receipts) == 10 and all(r["ok"] and r["images"] == 3 for r in receipts)
(proof/"batch.json").write_text(json.dumps(receipts, indent=2)+"\n")
for i in range(5):
    left, right = [proof/"batch"/receipts[k]["output"] for k in (i,i+5)]
    assert left.read_bytes() == right.read_bytes(), "same input must give reproducible archive"
    fmt = formats[i]
    for n,blob in enumerate(archive(left,names(fmt)),11):
        if fmt == "svg":
            svg(blob,n)
        else:
            im = picture(blob)
            if fmt in ("tga","tiff"):
                assert im.getpixel((10,26)) == (0,0,0,0)
                assert im.getpixel((48,30)) == (242,32,65,255), "bone translation"
                assert im.getpixel((102,30)) == (0,183,232,255), "hidden moving mask"
                assert im.getpixel((80,30))[3] == 0, "mask clipping"
                assert sum(im.getpixel((x,y))[3] > 0 for y in range(52,96) for x in range(161)) > 100
assert not any(x["ok"] for x in run("batch",request,1))
bad = proof/"bad.animuse"; bad.write_text("{}")
try:
    mixed = run("mixed",["--frame",12,bad,source],1)
    assert [x["ok"] for x in mixed] == [False,True]
finally:
    bad.unlink()
loose = run("loose",["--split","--loose","--range","11:13",source])[0]
for name in splits:
    assert (proof/"loose"/loose["output"]/name).read_bytes() == (proof/"transfer.frames"/name).read_bytes()
run("syntax",["--frame","1","--range","1:2",source],2)
print("PASS standalone process: 2 inputs × 5 formats × 3 frames, independent SVG and Cairo pixels, repeatability, no-overwrite, mixed failure and loose split.")

