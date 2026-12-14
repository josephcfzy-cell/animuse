"""Independent Pillow, TIFF scanline and optional libtiff validation."""
import ctypes as C
import ctypes.util
import io
import json
from pathlib import Path
import struct
import subprocess
import sys
import tempfile
import zipfile
from PIL import Image

proof = Path(sys.argv[1]).resolve()
cli = Path(sys.argv[2]).resolve()
formats = {"bmp32": "bmp", "tga-rle": "tga", "tiff-packbits": "tiff",
           "tiff16": "tiff", "tiff16-packbits": "tiff"}
lib = ctypes.util.find_library("tiff")
if lib:
    lib = C.CDLL(lib)
    lib.TIFFOpen.argtypes = [C.c_char_p, C.c_char_p]
    lib.TIFFOpen.restype = C.c_void_p
    lib.TIFFNumberOfStrips.argtypes = [C.c_void_p]
    lib.TIFFNumberOfStrips.restype = C.c_uint32
    lib.TIFFReadEncodedStrip.argtypes = [C.c_void_p, C.c_uint32, C.c_void_p, C.c_ssize_t]
    lib.TIFFReadEncodedStrip.restype = C.c_ssize_t
    lib.TIFFClose.argtypes = [C.c_void_p]
    lib.TIFFClose.restype = None

pixels = decoded = strips = 0

def unpacket(blob, units, lines, tiff):
    # Stop explicitly at each row; tolerate neither crossing runs nor junk.
    n = 0
    out = bytearray()
    unit = 1 if tiff else 4
    for _ in range(lines):
        left = units
        while left:
            code = blob[n]
            n += 1
            if code < 128:
                count = code + 1
                out.extend(blob[n:n+unit*count])
                n += unit*count
            else:
                count = 257-code if tiff else code-127
                assert not (tiff and code == 128)
                out.extend(blob[n:n+unit]*count)
                n += unit
            assert count <= left
            left -= count
    assert n == len(blob)
    return bytes(out)

def decode(profile, blob, w, h):
    global decoded, pixels, strips
    with Image.open(io.BytesIO(blob)) as image:
        assert image.size == (w, h) and image.mode == "RGBA"
        image.load()
        data = image.tobytes()
        if profile == "bmp32":
            assert image.format == "BMP"
            assert struct.unpack_from("<I", blob, 2)[0] == len(blob) == 122+w*h*4
            assert struct.unpack_from("<IIiiHHI", blob, 10) == (122,108,w,h,1,32,3)
            assert struct.unpack_from("<5I", blob, 54) == (0xff0000,0xff00,0xff,0xff000000,0x73524742)
        elif profile == "tga-rle":
            assert image.format == "TGA" and blob[:3] == bytes([0,0,10])
            assert blob[16:18] == bytes([32,40])
            bgra = unpacket(blob[18:],w,h,False)
            assert all(bgra[c::4] == data[d::4] for c,d in enumerate([2,1,0,3]))
        else:
            assert image.format == "TIFF"
            deep = profile.startswith("tiff16")
            packed = profile.endswith("packbits")
            tags = image.tag_v2
            assert tags[258] == ((16 if deep else 8),)*4
            assert tags[259] == (32773 if packed else 1)
            assert tags[262] == 2 and tags[277] == 4 and tags[284] == 1 and tags[338] == (2,)
            assert tags[278] == h and tags[273] == (206,)
            assert tags[279] == (len(blob)-206,)
            row = w*(8 if deep else 4)
            raw = unpacket(blob[206:],row,h,True) if packed else blob[206:]
            assert len(raw) == h*row
            if lib:
                with tempfile.NamedTemporaryFile(suffix=".tiff") as tmp:
                    tmp.write(blob)
                    tmp.flush()
                    owner = lib.TIFFOpen(str(tmp.name).encode(),b"r")
                    assert owner
                    try:
                        buf = C.create_string_buffer(len(raw))
                        # libtiff can internally split a single uncompressed
                        # TIFF strip into shorter strips for memory bounds.
                        cursor = 0
                        for strip in range(lib.TIFFNumberOfStrips(owner)):
                            n = lib.TIFFReadEncodedStrip(owner,strip,C.byref(buf,cursor),len(raw)-cursor)
                            assert n > 0, (profile,w,h,strip,n)
                            cursor += n
                            strips += 1
                        assert cursor == len(raw) and buf.raw == raw
                    finally:
                        lib.TIFFClose(owner)
            if not deep:
                assert raw == data
            data = raw
    decoded += 1
    pixels += w*h
    return data

def expected(w,h,frame=None,deep=False):
    out = bytearray()
    maximum = 65535 if deep else 255
    for y in range(h):
        for x in range(w):
            if frame is not None:
                a = 255 if x < 48 else 128 if x < 100 else 0
                src = [v*a//255 for v in ((x+frame)%256,2*y,(x+y)%256)]
            else:
                u = 7 if y == 1 else x//3 if y == 2 else x
                a = 0 if y == 0 else 255 if y == 3 else (u*23+17)%256
                src = [(u*c+1)%(a+1) if a else 99 for c in (7,5,3)]
            rgba = [(v*maximum + a//2)//a if a else 0 for v in src] + [a*(257 if deep else 1)]
            out.extend(struct.pack("<4H" if deep else "<4B", *rgba))
    return bytes(out)

def frames(file,fmt):
    with zipfile.ZipFile(file) as z:
        assert z.testzip() is None
        assert z.namelist() == [f"frame_{i:05}.{fmt}" for i in (11,12,13)]
        return [z.read(name) for name in z.namelist()]

for profile,fmt in formats.items():
    deep = profile.startswith("tiff16")
    for w in [1,2,3,31,32,33,127,128,129,255,256,257,513]:
        image = (proof / f"edge-{w}-{profile}.{fmt}").read_bytes()
        assert decode(profile,image,w,5) == expected(w,5,deep=deep)
    seq = frames(proof / f"{profile}.zip",fmt)
    still = (proof / f"{profile}.{fmt}").read_bytes()
    assert seq[1] == still and len(set(seq)) == 3
    for i,blob in enumerate(seq,11):
        assert decode(profile,blob,161,97) == expected(161,97,i,deep)
with zipfile.ZipFile(proof/"split16.zip") as z:
    assert z.testzip() is None
    assert z.namelist() == [f"{name}/frame_{i:05}.tiff" for name in ("01-Red","02-Ribbon") for i in (11,12,13)]
    for name in z.namelist():
        assert decode("tiff16-packbits",z.read(name),80,48) == expected(80,48,int(name[-10:-5]),True)
assert Image.open(proof/"quality85.jpg").quantization != Image.open(proof/"host.jpg").quantization
assert (proof/"tiff16-packbits.tiff").stat().st_size < (proof/"tiff16.tiff").stat().st_size
assert (proof/"tga-rle.tga").stat().st_size < (proof/"host.tga").stat().st_size

def run(folder,*args,status=0):
    p = subprocess.run([str(cli),"--output",str(proof/folder),*map(str,args)],capture_output=True,text=True,timeout=60)
    assert p.returncode == status, (args,p.stderr,p.stdout)
    return [json.loads(line) for line in p.stdout.splitlines()]

manifest = proof/"profiles.json"
jobs = [dict(source="Transfer.animuse",profile=p,format=f,first=11,last=13,transparent=True) for p,f in formats.items()]
manifest.write_text(json.dumps({"version":1,"jobs":jobs},indent=2))
dry = run("profiles","--manifest",manifest,"--dry-run")
assert not (proof/"profiles").exists()
actual = run("profiles","--manifest",manifest)
assert len(actual) == len(dry) == len(jobs)
reference = []
for r in json.loads((proof/"batch.json").read_text()):
    if r["format"] == "tiff":
        reference = [Image.open(io.BytesIO(x)).tobytes() for x in frames(proof/"batch"/r["output"],"tiff")]
        break
assert len(reference) == 3
deepref = []
for job,pre,done in zip(jobs,dry,actual):
    profile = job["profile"]
    assert pre.pop("mode") == "preflight" and done == pre
    assert done["profile"] == profile and done["format"] == job["format"]
    assert done["first"] == 11 and done["last"] == 13 and done["images"] == 3
    blobs = frames(proof/"profiles"/done["output"],done["format"])
    content = [decode(profile,x,161,97) for x in blobs]
    if profile == "tiff16":
        deepref = content
    elif profile == "tiff16-packbits":
        assert content == deepref
    else:
        assert content == reference
    direct = run("direct-"+profile,"--format",job["format"],"--profile",profile,"--transparent","--frame","12",proof/job["source"])
    assert blobs[1] == (proof/("direct-"+profile)/direct[0]["output"]).read_bytes()
for change in [dict(format="jpg"),dict(profile="rle"),dict(profile=None),dict(profile="/tmp/test"),
               dict(profile=1),dict(quality=85),dict(first=12,last=11),dict(format="mp4",audio=False)]:
    bad = proof/"invalid-profile.json"
    bad.write_text(json.dumps({"version":1,"jobs":[{**jobs[0],**change}]}))
    run("invalid","--manifest",bad,status=2)
for args in [("--format","tga","--profile","tiff16"),("--format","tiff,tga","--profile","tga-rle"),
             ("--format","tga","--profile","tga-rle","--quality","1"),("--format","bmp","--profile","rgba")]:
    run("invalid",*args,proof/"Transfer.animuse",status=2)
assert not (proof/"invalid").exists()
print(f"PASS 5 bitmap profiles: {decoded} decoded images, {pixels} pixels incl. {strips} libtiff strips, exact synthetic RGBA8/16, packet rows, CLI vs manifest, 12 invalid requests without writes.")
