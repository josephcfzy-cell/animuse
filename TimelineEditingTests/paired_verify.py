"""Independent check of a T11 move. Read only the local L22 fixtures and the new proof packs."""
from pathlib import Path
import hashlib, io, json, sys, wave, zipfile
import array

def unpack(file):
    with zipfile.ZipFile(file) as z:
        assert z.testzip() is None
        return json.loads(z.read("project.json")), {n: z.read(n) for n in z.namelist() if n != "project.json"}

def stereo(data):
    with wave.open(io.BytesIO(data),"rb") as w:
        assert (w.getnchannels(),w.getsampwidth(),w.getframerate()) == (2,2,48000)
        pcm = array.array("h", w.readframes(w.getnframes()))
        if sys.byteorder != "little": pcm.byteswap()
        return pcm

def lane(project):
    found = [l["stageLane"]["video"] for l in project["layers"] if "video" in l.get("stageLane",{})]
    assert len(found) == 1
    return found[0]

a,b = map(Path,sys.argv[1:])
stereo_samples = 0
offset_error = 0
for name, old, pos, length in [("sound-import",5,12,12),("sound-reverse",8,3,16),("published",8,3,16)]:
    original, files = unpack(a/f"{name}.animuse-pack")
    moved, sources = unpack(b/f"{name}-moved.animuse-pack")
    assert files == sources, "moved clip must preserve the exact contents of both audio tracks"
    before, after = lane(original), lane(moved)
    mix = moved["audioArrangement"]
    clip, = mix["clips"]
    stem = files["mixer/"+clip["source"]["fileName"]]
    key = after["playback"]["window"]
    assert key["sound"] == clip["id"] and key["soundStamp"]["sha256"] == hashlib.sha256(stem).hexdigest()
    assert clip["start"] == after["span"]["start"] == pos*1001/24000
    assert abs(after["span"]["end"] - (pos+length)*1001/24000) < 1e-12
    assert mix["needsRender"] is True
    assert before["span"]["start"] == old*1001/24000
    before["span"] = after["span"]
    original["audioArrangement"]["clips"][0]["start"] = clip["start"]
    original["audioArrangement"]["needsRender"] = True
    assert original == moved, "no collateral edits"
    source = stereo(stem)
    expected_count = length*2002
    assert len(source) == 2*expected_count
    pcm = stereo((b/f"{name}-mix.wav").read_bytes())
    assert len(pcm) == 2*2002*26
    lo,hi = pos*2002*2, (pos+length)*2002*2
    assert not any(pcm[:lo]) and not any(pcm[hi:])
    err = max(abs(y-x) for x,y in zip(source,pcm[lo:hi]))
    assert err <= 1
    stereo_samples += expected_count
    offset_error = max(offset_error,err)
    print(f"PASS {name}: [{pos},{pos+length}), PCM=[{lo//2},{hi//2}), source+master bytes unchanged")
print(f"PASS T11 independent AV: {stereo_samples} stereo pairs; max PCM16 error={offset_error}")
