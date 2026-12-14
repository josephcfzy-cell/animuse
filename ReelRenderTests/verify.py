#!/usr/bin/env python3
"""Independent picture/PCM decode; only the CLI renders. Python 3.9+, FFmpeg."""
import array
import hashlib
import io
import json
import math
import os
from pathlib import Path
import signal
import subprocess
import sys
import uuid
import wave
import zipfile


def check(value, reason):
    if not value:
        raise RuntimeError(reason)


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def decode(file, *args):
    return subprocess.check_output(["ffmpeg", "-v", "error", "-xerror", "-nostdin", "-threads", "1",
                                    "-i", str(file), *args, "-"], timeout=90)


def hashes(file):
    data = decode(file, "-map", "0:v:0", "-fps_mode", "passthrough", "-f", "framemd5").decode()
    return [row.split(",")[-1].strip() for row in data.splitlines() if row and not row.startswith("#")]


def stream(file):
    result = subprocess.check_output(["ffprobe", "-v", "error", "-show_streams", "-of", "json", str(file)])
    return json.loads(result)["streams"]


def timing(file, expected, fps):
    result = subprocess.check_output(["ffprobe", "-v", "error", "-threads", "1", "-select_streams", "v:0",
                                      "-show_entries", "frame=pts", "-of", "json", str(file)])
    times = [int(f["pts"]) for f in json.loads(result)["frames"]]
    check(times == [i * 1024 for i in range(expected)], "decoded PTS gap, duplication, shift or wrong count")
    video = stream(file)[0]
    check(video["codec_name"] == "h264" and video["pix_fmt"] == "yuv420p"
          and video["time_base"] == f"1/{fps * 1024}" and int(video["duration_ts"]) == expected * 1024, video)
    return video["width"], video["height"]


def pcm(file, expected):
    audio = stream(file)[1]
    check(audio["codec_name"] == "aac" and audio["sample_rate"] == "48000" and audio["channels"] == 2
          and int(audio["start_pts"]) == 0 and abs(audio["duration_ts"] - expected) <= 1, audio)
    result = array.array("h", decode(file, "-map", "0:a:0", "-ac", "2", "-ar", "48000", "-f", "s16le"))
    if sys.byteorder != "little":
        result.byteswap()
    check(expected <= len(result) // 2 < expected + 1024, "bad decoded length incl. AAC tail")
    return result[:expected * 2]


def sample(frame, fps):
    return (frame * 48000 + fps // 2) // fps


def correlation(a, b):
    check(len(a) == len(b) and len(a) > 0, "mismatched correlation windows")
    return sum(x * y for x, y in zip(a, b)) / math.sqrt(sum(x*x for x in a) * sum(y*y for y in b))


def rms(a):
    return math.sqrt(sum(x*x for x in a) / len(a))


def prove(out, count, fps, originals=None):
    """Validate a complete export from the queue journal *against decoded bytes*."""
    jobs = json.loads((out / "queue.json").read_text())["rows"]
    files = [out / j["movie"]["file"] for j in jobs]
    reel = files[-1]
    clips = [hashes(f) for f in files[:-1]]
    expected = sum(count)
    w, h = timing(reel, expected, fps)
    decoded = hashes(reel)
    check([len(hs) for hs in clips] == count, "clip frames")
    check(decoded == sum(clips, []), "reel is not a frame-identical concatenation")
    check(len(set(decoded)) > 5, "static placeholder")
    boundaries = [sample(sum(count[:n]), fps) for n in range(len(count) + 1)]
    sound = pcm(reel, boundaries[-1])
    result = dict(size=[w,h], fps=fps, frames=expected, cuts=[sum(count[:n]) for n in range(len(count))],
                  pcmFrameBoundaries=boundaries, decodedPicturesMatch=expected, distinctPictures=len(set(decoded)),
                  pictureOrderSHA256=hashlib.sha256("".join(decoded).encode()).hexdigest(), fileSHA256=sha(reel))
    if originals:
        matches = []
        for i, path in enumerate(originals):
            with zipfile.ZipFile(path) as z:
                wav = z.read(next(n for n in z.namelist() if n.startswith("audio/")))
            with wave.open(io.BytesIO(wav)) as f:
                check((f.getsampwidth(), f.getnchannels(), f.getframerate()) == (2,2,48000), "expected stereo 48k PCM16")
                ref = array.array("h", f.readframes(f.getnframes()))
                if sys.byteorder != "little":
                    ref.byteswap()
            left = 2 * boundaries[i]
            right = 2 * boundaries[i+1]
            matches.append(round(correlation(sound[left:right], ref), 6))
        check(min(matches) > .98, "original master timing differs: " + str(matches))
        result["originalStereoCorrelation"] = matches
    else:
        # A visible moving white marker over three different coloured canvases.
        # Inspect *all* 54 display frames, including the two hard cuts.
        raw = decode(reel, "-map", "0:v:0", "-pix_fmt", "rgb24", "-fps_mode", "passthrough", "-f", "rawvideo")
        for shot, frames in enumerate(count):
            centres = []
            for i in range(frames):
                offset = (i + sum(count[:shot])) * w * h * 3
                rgb = raw[offset:offset + 3]
                check(rgb[shot] > max(rgb[(shot+1)%3], rgb[(shot+2)%3]) + 45, "wrong shot order / background")
                row = raw[offset + (h//2)*w*3:offset + (h//2+1)*w*3]
                pixels = [j for j in range(w) if min(row[j*3:j*3+3]) > 210]
                check(len(pixels) >= 6, "missing animated marker")
                centres.append(sum(pixels)/len(pixels))
            check(centres[-1] - centres[0] > w * .65, "marker does not move across the frame")
        check(len(stream(files[1])) == 1, "mute shot should not contain a synthetic audio track")
        a,b,c,d = boundaries
        channels = [sound[::2], sound[1::2]]
        check(rms(channels[0][b+2048:c-2048]) < 3 and rms(channels[1][b+2048:c-2048]) < 3, "silent middle moved")
        matches = []
        for shot, f, channel, left, right in [(0,440,0,a,b),(2,880,1,c,d)]:
            # The first input ends early; the last extends past its cut.
            margin = 9000 if shot == 0 else 2048
            window = channels[channel][left+2048:right-margin]
            ref = [sine(n,f) for n in range(2048, right-left-margin)]
            matches.append(round(correlation(window,ref), 6))
            check(rms(channels[1-channel][left+2048:right-2048]) < 4, "unexpected channel signal")
        check(min(matches) > .99, "wrong tone, channel swap or audible timing slip: " + str(matches))
        check(rms(channels[0][b-6000:b-2400]) < 3, "short master missing the required end padding")
        result["toneCorrelation"] = matches
        result["middleRMS"] = [round(rms(channel[b+2048:c-2048]),3) for channel in channels]
    print("PASS decoded video+audio", json.dumps(result, sort_keys=True), flush=True)
    return result


def sine(i, f):
    return int(13000*math.sin(2*math.pi*f*i/48000))


def fixture(root, index, frames, fps=29, *, stale=False):
    def uid(tag):
        return str(uuid.uuid5(uuid.NAMESPACE_DNS, "reel-test-" + str(index) + "-" + tag))
    def track(value=0, discrete=False):
        return dict(keys=[], defaultValue=value, isDiscrete=discrete)
    def key(i,x):
        return dict(id=uid("key"+str(i)),time=i/fps,value=x,easing="linear")
    w,h = 224,128
    commands = [{cmd: {"_0":dict(x=x,y=y)}} for cmd,x,y in
                [("move",-9,-20),("line",9,-20),("line",9,20),("line",-9,20)]] + [{"close":{}}]
    shape = dict(commands=commands,fillHex="#FFFFFF",opacity=1,strokeWidth=0)
    bounds = dict(minX=-9,minY=-20,maxX=9,maxY=20)
    x = track(0); x["keys"] = [key(0,20),key(frames-1, w-20)]
    y = track(h/2); y["keys"] = [dict(key(0,h/2),id=uid("vertical"))]
    anim = dict(x=x,y=y,rotation=track(),scaleX=track(1),scaleY=track(1),opacity=track(1),switchIndex=track(0,True))
    marker = dict(id=uid("marker"),kind="vector",name="Moving white marker",tags=[],order=0,
                  art=dict(shapes=[shape],bounds=bounds),bounds=bounds,pivot=dict(x=0,y=0),
                  anim=anim,bindingMode="rigid",boundBoneIDs=[],childIDs=[],visible=True)
    exposure = dict(angle=90,samples=3,grain=.06,seed=2066,phase=0)
    p = dict(name="Test shot "+str(index),version=1,fps=fps,duration=frames/fps,canvasWidth=w,canvasHeight=h,
             backgroundHex=["#B22429","#159055","#2545B0"][index%3],transparentBackground=False,
             layers=[marker],bones=[],assets=[],loop=False,
             camera=dict(x=track(w/2),y=track(h/2),zoom=track(1),useTrackCenter=True,exposure=exposure))
    file = root / ("shot-"+str(index)+".animuse-pack")
    with zipfile.ZipFile(file,"w",compression=zipfile.ZIP_STORED) as archive:
        if index in (0,2):
            total = sample(frames,fps) + (-8192 if index == 0 else 8192)
            sound = array.array("h")
            for n in range(total):
                sound.extend([sine(n,440),0] if index == 0 else [0,sine(n,880)])
            if sys.byteorder != "little":
                sound.byteswap()
            buf = io.BytesIO()
            with wave.open(buf,"wb") as wav:
                wav.setparams((2,2,48000,total,"NONE","not compressed"))
                wav.writeframes(sound.tobytes())
            p["audio"] = dict(fileName="cue.wav",displayName="QA",duration=total/48000)
            if stale:
                clip = dict(id=uid("clip"),source=p["audio"],start=0,trimIn=0,length=total/48000,
                            gain=1,pan=0,muted=False,fadeIn=0,fadeOut=0)
                p["audioArrangement"] = dict(clips=[clip],needsRender=True)
            archive.writestr("audio/cue.wav",buf.getvalue())
        archive.writestr("project.json",json.dumps(p,separators=(",",":")))
    return file


def test(exe, root):
    root.mkdir(parents=True,exist_ok=True)
    parts = [fixture(root,i,n) for i,n in enumerate([17,18,19])]
    original = [sha(p) for p in parts]
    out = root / "run"
    base = [exe,"--output",out,*parts]

    def invoke(cmd, expected=0):
        result = subprocess.run([str(s) for s in cmd],text=True,capture_output=True,timeout=120)
        check(result.returncode == expected, (cmd,result.returncode,result.stdout,result.stderr))
        return [json.loads(line) for line in result.stdout.splitlines()]

    # Cooperative cancellation during the second job.
    with subprocess.Popen(base,stdout=subprocess.PIPE,text=True) as process:
        records = []
        try:
            for line in process.stdout:
                e = json.loads(line)
                records.append(e)
                if e.get("job") == 2 and e["event"] == "rendering":
                    process.send_signal(signal.SIGTERM)
                    break
            process.communicate(timeout=15)
        finally:
            if process.poll() is None:
                process.kill()
        check(process.returncode == 130, ("SIGTERM not handled",process.returncode,records))
    check(not list(out.glob(".render-*")), "cancel leaked scratch")
    queue = out / "queue.json"
    checkpoint = json.loads(queue.read_text())
    check(["movie" in j for j in checkpoint["rows"]] == [True,False,False,False], "checkpoint was not committed")
    first = out / checkpoint["rows"][0]["movie"]["file"]
    retained = sha(first)
    invoke(base,2)
    resume = [*base,"--resume"]
    invoke([*resume,"--half"],2)
    invoke([exe,"--output",out,"--resume",*reversed(parts)],2)
    import fcntl
    fd = os.open(out,os.O_RDONLY)
    try:
        fcntl.flock(fd,fcntl.LOCK_EX|fcntl.LOCK_NB)
        invoke(resume,2)
    finally:
        os.close(fd)
    check(invoke(resume)[0]["reused"] == 1 and sha(first) == retained, "lost completed clip on resume")
    print("PASS SIGTERM cleanup, lock exclusion, retained clip, order/settings mismatch, explicit resume",flush=True)
    details = prove(out,[17,18,19],29)
    check(invoke(resume)[0]["reused"] == 4 and len(list(out.glob("*.mp4"))) == 4, "rerendered unchanged queue")
    done = json.loads(queue.read_text())
    second = out / done["rows"][1]["movie"]["file"]
    raw = bytearray(second.read_bytes())
    raw[len(raw)//2] ^= 1
    second.write_bytes(raw)
    recovered = invoke(resume)
    check(recovered[0]["reused"] == 2 and second.read_bytes() == raw, "same-length tamper not detected or original overwritten")
    after = prove(out,[17,18,19],29)
    check(details["pictureOrderSHA256"] == after["pictureOrderSHA256"], "nondeterministic resumed image sequence")
    check([sha(p) for p in parts] == original, "mutated input")
    check(not list(out.glob(".render-*")), "leftover scratch")
    print("PASS repeat is idempotent; a one-byte edit invalidates only its shot + dependent reel", flush=True)
    protected = queue.read_bytes()
    bad = json.loads(protected)
    bad["rows"][0]["movie"]["file"] = "../" + first.name
    queue.write_text(json.dumps(bad))
    invoke(resume,2)
    queue.write_bytes(protected)
    bad_rate = fixture(root,4,18,24)
    mismatch = invoke([exe,"--output",root/"mismatch",parts[1],bad_rate],2)
    check(any(r["event"]=="failed" and r["kind"]=="reel" for r in mismatch),"bad rate accepted")
    check(len(list((root/"mismatch").glob("*.mp4"))) == 2,"valid standalone clips missing")
    (root/"stale").mkdir()
    stale = fixture(root/"stale",0,31,stale=True)
    invoke([exe,"--clips","--output",root/"dirty",stale],2)
    muted = invoke([exe,"--mute","--half","--output",root/"mute",stale,parts[1]])
    final = next(m for m in muted if m["event"]=="completed" and m["kind"]=="reel")
    path = root/"mute"/final["file"]
    check(len(stream(path))==1 and timing(path,49,29)==(112,64),"mute and half-size output")
    print("PASS path rejection, fps mismatch preserves clips, stale mix blocked, explicit half-size mute",flush=True)


if __name__ == "__main__":
    if sys.argv[1] == "--observatory":
        result = prove(Path(sys.argv[2]),[96,96],24,[Path(p) for p in sys.argv[3:5]])
        if len(sys.argv)>5:
            Path(sys.argv[5]).write_text(json.dumps(result,indent=2)+"\n")
    else:
        test(Path(sys.argv[1]).resolve(),Path(sys.argv[2]).resolve())
