#!/usr/bin/env python3
"""Optional production clock stress: 3 × 20-minute 24 fps synthetic projects.
Tiny 96x54 test raster; this exercises length and sync, *not* high-res throughput.
"""
import array
import json
from pathlib import Path
import subprocess
import sys
import zipfile
from verify import check, correlation, fixture, hashes, rms, sha, sine, stream, timing


def make(folder, i):
    p = fixture(folder, i, 24, 24)
    with zipfile.ZipFile(p) as z:
        doc = json.loads(z.read("project.json"))
        cue = z.read("audio/cue.wav") if i != 1 else None
    doc["duration"] = 1200
    doc["canvasWidth"], doc["canvasHeight"] = 96, 54
    doc["camera"].pop("exposure")
    doc["camera"]["x"]["defaultValue"], doc["camera"]["y"]["defaultValue"] = 48, 27
    anim = doc["layers"][0]["anim"]
    anim["x"]["keys"][0]["value"], anim["x"]["keys"][1]["value"] = 10, 86
    anim["x"]["keys"][1]["time"] = 1200
    anim["y"]["keys"][0]["value"] = 27
    with zipfile.ZipFile(p,"w",compression=zipfile.ZIP_STORED) as z:
        if cue:
            z.writestr("audio/cue.wav",cue)
        z.writestr("project.json", json.dumps(doc))
    return p


def sound(file, seconds):
    raw = subprocess.check_output(["ffmpeg","-nostdin","-v","error","-xerror","-ss",str(seconds),
                                   "-i",str(file),"-t","0.5","-map","0:a:0","-f","s16le","-"])
    arr = array.array("h", raw)
    if sys.byteorder != "little":
        arr.byteswap()
    check(len(arr) == 48000,"short PCM window")
    return [arr[::2], arr[1::2]]


def verify(folder):
    entries = json.loads((folder / "queue.json").read_text())["rows"]
    clips = [folder / entry["movie"]["file"] for entry in entries]
    reel = clips[-1]
    check(timing(reel,86400,24) == (96,54),"bad 60-minute raster/clock")
    frames = hashes(reel)
    for i, clip in enumerate(clips[:-1]):
        check(hashes(clip)==frames[i*28800:(i+1)*28800], "picture mismatch in cut "+str(i))
    track = stream(reel)[1]
    check(track["time_base"]=="1/48000" and track["duration_ts"]==172800000 and track["start_pts"]==0,"bad PCM clock")
    matched = []
    for t,f,channel in [(0,440,0),(2400,880,1)]:
        samples = sound(reel,t)
        r = correlation(samples[channel][2048:],[sine(n,f) for n in range(2048,24000)])
        check(r>.99 and rms(samples[1-channel][2048:])<5, "cue phase, position or channel shifted")
        matched.append(round(r,6))
    for t in (1199,1200,1800,2399,3599):
        check(max(map(rms,sound(reel,t))) < 3, "unwanted sound in silent interval")
    result = dict(durationSeconds=3600, size=[96,54], frames=len(frames), fps=24, cuts=[0,28800,57600],
                  decodedPicturesMatch=86400, pcmFrames=172800000, cueAtSeconds=[0,2400],
                  toneCorrelation=matched, silentWindowSeconds=[1199,1200,1800,2399,3599], fileSHA256=sha(reel))
    (folder.parent / "hour.json").write_text(json.dumps(result,indent=2)+"\n")
    print("PASS 60-minute timeline",json.dumps(result,sort_keys=True))


if __name__ == "__main__":
    root = Path(sys.argv[2]).resolve()
    if sys.argv[1] != "--verify":
        root.mkdir(parents=True,exist_ok=False)
        files = [make(root,i) for i in range(3)]
        subprocess.run([str(Path(sys.argv[1]).resolve()),"--output",str(root/"out"),*files],check=True)
    verify(root/"out")
