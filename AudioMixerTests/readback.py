"""Recompute every signed PCM16 output independently from the packed sources."""
import ctypes, hashlib, io, json, math, struct, sys, wave, zipfile
from bisect import bisect_right
from pathlib import Path

root = Path(sys.argv[1])
hz, count = 48000, 96000
def tick(t): return math.floor(t*hz+0.5)
def f(x): return ctypes.c_float(x).value
def pcm(raw):
    with wave.open(io.BytesIO(raw), "rb") as src:
        assert (src.getnchannels(),src.getframerate(),src.getsampwidth()) == (2,hz,2)
        n = src.getnframes()
        return struct.unpack("<%dh" % (2*n), src.readframes(n))
with zipfile.ZipFile(root/"Mix.animuse-pack") as package:
    assert package.testzip() is None
    p = json.loads(package.read("project.json"))
    arrangement = p["audioArrangement"]
    master = package.read("audio/Mix.wav")
    assert not arrangement["needsRender"] and arrangement["printedFileName"] == "Mix.wav"
    assert master == (root/"Mix.wav").read_bytes() == (root/"Again.wav").read_bytes()
    assert master != (root/"Static.wav").read_bytes()
    files = {s:pcm(package.read("mixer/"+s)) for s in ["lead.wav","bed.wav"]}
with zipfile.ZipFile(root/"Draft.animuse-pack") as draft:
    unprinted = json.loads(draft.read("project.json"))["audioArrangement"]
    assert unprinted["needsRender"] and draft.read("audio/Mix.wav") == master
    assert len(unprinted["clips"][0]["automation"]["pan"]) == 3
clips = arrangement["clips"]
assert len(clips) == 3 and clips[2]["muted"]
assert len(clips[0]["automation"]["pan"]) == 4
assert sum(len(keys) for clip in clips for keys in clip["automation"].values()) == 13
def channel(keys):
    samples = [key["sample"] for key in keys]
    def at(s):
        k = bisect_right(samples,s)
        if k == 0: return keys[0]["value"]
        l = keys[k-1]
        if k == len(keys) or l["curve"] == "hold": return l["value"]
        r = keys[k]
        x = (s-l["sample"])/(r["sample"]-l["sample"])
        y = x*x*(3-2*x) if l["curve"] == "smooth" else x
        return l["value"] + y*(r["value"]-l["value"])
    return at
out = [0.0]*(2*count)
for clip in clips:
    if clip["muted"]: continue
    audio = files[clip["source"]["fileName"]]
    start = tick(clip["start"])
    offset = tick(clip["trimIn"])
    length = min(count-start,tick(clip["length"]))
    attack,release = tick(clip["fadeIn"]),tick(clip["fadeOut"])
    gain,pan = (channel(clip["automation"][lane]) for lane in ("gain","pan"))
    for i in range(length):
        s = offset+i
        g = gain(s)*clip["gain"]
        p = max(-1,min(1,pan(s)+clip["pan"]))
        e = f(min(1,i/attack,(length-i-1)/release))
        for side,b in enumerate((min(1,1-p),min(1,1+p))):
            sample = f(audio[2*s+side]/32767)
            result = f(f(sample*f(g*b))*e)
            j = 2*(start+i)+side
            out[j] = f(out[j]+result)
assert 0.1 < max(map(abs,out)) < 0.98
observed = pcm(master)
expected = tuple(int(f(value*32767)) for value in out)
assert observed == expected, next((i//2,i%2,x,y) for i,(x,y) in enumerate(zip(expected,observed)) if x!=y)
print("PASS S04 independent WAV: 96000 stereo frames / 192000 PCM16 samples exactly match original source automation, Δmax=0, sha256="+hashlib.sha256(master).hexdigest())

# Bus path: group from the actual stored clip UUID links, not bus order or
# hard-coded fixture gains. Decode exported PCM16, don't trust a Swift hash.
with zipfile.ZipFile(root/"Submix.animuse-pack") as pack:
    assert pack.testzip() is None
    pub = json.loads(pack.read("project.json"))
    data = pub["audioArrangement"]
    assert pub["audio"]["fileName"] == data["printedFileName"] == "Submix.wav"
    assert not data["needsRender"]
    bus_master = pack.read("audio/Submix.wav")
    assert bus_master == (root/"Submix.wav").read_bytes() == (root/"SubmixAgain.wav").read_bytes()
    assert bus_master != master
    for name in files:
        assert pcm(pack.read("mixer/"+name)) == files[name]
with zipfile.ZipFile(root/"SubmixDraft.animuse-pack") as package:
    assert package.testzip() is None
    recipe = json.loads(package.read("project.json"))["audioArrangement"]
    assert recipe["needsRender"] and package.read("audio/Mix.wav") == master
    assert recipe["buses"] == data["buses"] and recipe["clips"] == data["clips"]
bus_rows = data["buses"]
assert [b["slot"] for b in bus_rows] == [2,7]
assert sum(len(keys) for b in bus_rows for keys in b["automation"].values()) == 11
assignments = {b["id"]:b["slot"] for b in bus_rows}
assert [assignments.get(c.get("busID")) for c in data["clips"]] == [2,7,2,2,None]
groups = {n: [0.0]*(2*count) for n in [0,2,7]}
def faders(item):
    gain = channel(item["automation"]["gain"])
    pan = channel(item["automation"]["pan"])
    def weights(frame):
        g = item["gain"] * gain(frame)
        p = max(-1,min(1,item["pan"] + pan(frame)))
        return (f(g*min(1,1-p)),f(g*min(1,1+p)))
    return weights
for c in data["clips"]:
    if c["muted"]: continue
    dst = groups[assignments.get(c.get("busID"),0)]
    start = tick(c["start"])
    length = min(tick(c["length"]),count-start)
    attack,release = tick(c["fadeIn"]),tick(c["fadeOut"])
    offset = tick(c["trimIn"])
    audio = files[c["source"]["fileName"]]
    weights = faders(c)
    for i in range(length):
        tick_in = i+offset
        fade = f(min(1,i/attack,(length-i-1)/release))
        for side,mul in enumerate(weights(tick_in)):
            target = 2*(start+i)+side
            raw = f(audio[2*tick_in+side]/32767)
            dst[target] = f(dst[target]+f(f(raw*mul)*fade))
for b in bus_rows:
    weights = faders(b)
    dst = groups[b["slot"]]
    for i in range(count):
        for side,mul in enumerate(weights(i)):
            dst[2*i+side] = f(dst[2*i+side]*mul)
digests = set()
for label,active in [("",[0,2,7]),("Solo",[2]),("Both",[2,7]),("Muted",[7])]:
    actual = (root/("Submix"+label+".wav")).read_bytes()
    digests.add(hashlib.sha256(actual).hexdigest())
    full = [0.0]*(2*count)
    for n in active:
        full = [f(x+y) for x,y in zip(full,groups[n])]
    assert 0.01 < max(map(abs,full)) < 0.98
    expect = tuple(int(f(x*32767)) for x in full)
    measured = pcm(actual)
    assert len(measured) == 2*count
    assert measured == expect, next((label,i//2,i%2,x,y)
        for i,(x,y) in enumerate(zip(expect,measured)) if x!=y)
assert len(digests) == 4
print("PASS S04 BUS PCM: 4 independently decoded 48 kHz WAVs, 384000 stereo frames / 768000 PCM16 samples, Δmax=0; direct+bus, single solo, multi-solo, mute-over-solo; sha256="+hashlib.sha256(bus_master).hexdigest())

# T06. Use only the standard library. Derive marker positions from rational
# frame rate and raw source properties, not Swift ticks or stored DSP metadata.
from fractions import Fraction
def frame_tick(n):
    return int(Fraction(n*1001*hz,30000)+Fraction(1,2))
start = frame_tick(4)
source_bytes = (root/"StretchSource.wav").read_bytes()
raw = pcm(source_bytes)
with zipfile.ZipFile(root/"StretchDraft.animuse-pack") as draft:
    assert draft.testzip() is None
    assert draft.read("audio/StretchPlain.wav") == (root/"StretchPlain.wav").read_bytes()
    assert draft.read("mixer/StretchSource.wav") == source_bytes
    pending = json.loads(draft.read("project.json"))["audioArrangement"]
    assert pending["needsRender"] and pending["printedFileName"] == "StretchPlain.wav"
    assert pending["clips"][0]["stretchedSamples"] == frame_tick(43)-start
with zipfile.ZipFile(root/"StretchLong.animuse-pack") as pack:
    assert pack.testzip() is None
    assert pack.read("mixer/StretchSource.wav") == source_bytes
    assert pack.read("audio/StretchLong.wav") == (root/"StretchLong.wav").read_bytes() == (root/"StretchAgain.wav").read_bytes()
    project = json.loads(pack.read("project.json"))
    assert not project["audioArrangement"]["needsRender"]
    assert pending["clips"] == project["audioArrangement"]["clips"]
assert start == 6406 and frame_tick(43) - start == 62463 and frame_tick(39) == 62462
for title,end in [("Plain",start+hz),("Long",frame_tick(43)),("Short",frame_tick(23))]:
    output = pcm((root/("Stretch"+title+".wav")).read_bytes())
    assert len(output) == 2*frame_tick(90)
    left,right = output[::2],output[1::2]
    n = end-start
    assert not any(output[:2*start]) and not any(output[2*end:])
    assert all(r < -3200 for r in right[start:end]) # no dropouts or off-trim bleed
    assert abs(raw[2*3001+1] - right[start]) <= 1
    assert abs(raw[2*(3001+hz-1)+1] - right[end-1]) <= 1
    # A hard pan on the source half-second must move to the exact same
    # proportion of destination time regardless of local WSOLA offsets.
    cut = start+(n+1)//2
    assert all(a == -b and a > 3200 for a,b in zip(left[start:cut],right[start:cut]))
    assert not any(left[cut:])
    # Estimate pitch from full-rate PCM zero-crossing times (minus DC).
    mid = -0.35*32767
    crossings = [i+(mid-right[i])/(right[i+1]-right[i])
                 for i in range(start+2000,end-2000) if right[i] < mid <= right[i+1]]
    frequency = (len(crossings)-1)*hz/(crossings[-1]-crossings[0])
    assert abs(frequency-440) < 1.0, (title,frequency)
    assert all(95 < y-x < 125 for x,y in zip(crossings,crossings[1:])), title
    print(f"PASS T06 independent PCM16: {title} [{start}, {end}) = {n} stereo frames, pan @{cut}, measured {frequency:.3f} Hz; exact silence, source head/tail, anti-phase and original package bytes")
