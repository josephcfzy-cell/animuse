#!/usr/bin/env python3
"""Exercise the real Swift queue, FFmpeg encoders, journal & decode on restart.
The input sources are editable Animuse documents. No network/Apple frameworks.
"""
import hashlib, json, shutil, signal, subprocess, sys, zipfile
from pathlib import Path
from verify import check, fixture, hashes, prove, sha, timing


def invoke(command, expected=0):
    r = subprocess.run(command, capture_output=True, text=True, timeout=180)
    check(r.returncode == expected, (command,r.stdout,r.stderr))
    return [json.loads(line) for line in r.stdout.splitlines()]


def interrupted(command, after):
    rows = []
    with subprocess.Popen(command, stdout=subprocess.PIPE, text=True) as child:
        try:
            for line in child.stdout:
                row = json.loads(line)
                rows.append(row)
                if row["event"] == "span" and row["completed"] == after:
                    child.send_signal(signal.SIGTERM)
                    break
            child.communicate(timeout=30)
        finally:
            if child.poll() is None:
                child.kill()
        check(child.returncode == 130,("expected cooperative cancellation",child.returncode,rows))
    return rows


def make(root, index, frames, fps=29):
    src = fixture(root,index,frames,fps)
    with zipfile.ZipFile(src) as z:
        old = [(n,z.read(n)) for n in z.namelist()]
    with zipfile.ZipFile(src,"w",compression=zipfile.ZIP_STORED) as z:
        for name,data in old:
            if name=="project.json":
                doc = json.loads(data)
                doc["renderCheckpointSeconds"] = 1
                doc["name"] = ["晨光", "停顿", "归途"][index]
                data = json.dumps(doc,ensure_ascii=False,separators=(",",":")).encode()
            z.writestr(name,data)
    return src


def test(exe, base):
    base.mkdir(parents=True,exist_ok=False)
    proof = base / "proof"
    proof.mkdir()
    frames = [103,60,65]
    shots = [make(proof,i,n) for i,n in enumerate(frames)]
    originals = [sha(p) for p in shots]
    output = base / "interrupted"
    args = [exe,"--output",output,*shots]
    before = interrupted(args,2)
    cache = next(output.glob(".animuse-slices-*"))
    parts = list(cache.glob("*.mp4"))
    check(len(parts) == 2 and not list(output.glob("*.mp4")), "wrong partial cache")
    one = cache / "0.mp4"
    two = cache / "1.mp4"
    check(timing(one,29,29) == (224,128) and timing(two,29,29) == (224,128), "partial durations")
    kept = hashes(two)
    mutated = bytearray(one.read_bytes())
    mutated[len(mutated)//2] ^= 1
    one.write_bytes(mutated)
    invoke([*args,"--resume","--segment-seconds","2"],2)
    check(one.read_bytes()==mutated,"a mismatch changed the interrupted queue")
    rows = invoke([*args,"--resume"])
    spans = [row for row in rows if row["event"]=="span"]
    check([row["reused"] for row in spans]==[False,True]+[False]*8,spans)
    check(not list(output.glob(".animuse-slices-*")), "success must remove slice cache")
    check(not list(output.glob(".render-*")), "private scratch leaked")
    details = prove(output,frames,29)
    movie = next(row for row in rows if row.get("kind")=="reel" and row["event"]=="completed")
    assembled = output/movie["file"]
    uninterrupted = base / "uninterrupted"
    full = invoke([exe,"--output",uninterrupted,*shots])
    rendered = uninterrupted/next(row for row in full if row.get("kind")=="reel" and row["event"]=="completed")["file"]
    check(hashes(rendered)==hashes(assembled), "decoded full render differs from resumed one")
    check(hashes(assembled)[29:58]==kept,"retained span was changed")
    check([sha(p) for p in shots]==originals,"source changed")
    check(invoke([*args,"--resume"])[0]["reused"]==4,"final clips not recoverable")
    check(invoke([exe,"--segment-seconds","601","--clips","--output",base/"invalid",shots[0]],2)==[],
          "bad slice override accepted")
    print("PASS SIGTERM in first shot, byte-corrupt first interval recomputed, second reused, picture-identical to clean pass")
    shutil.copyfile(assembled,proof/"Frame-Accurate-Resume.mp4")
    details.update({"preparedBeforeStop":2,"simulatedDamagedSegment":0,"resumedSegments":spans,
                    "sameDecodedFramesAsCleanRender":True,"sourceSHA256":originals,
                    "platform":"Linux Swift queue + Animuse SVG renderer + FFmpeg; not iOS/Metal"})
    (proof/"Evidence.json").write_text(json.dumps(details,indent=2)+"\n")
    (proof/"Segments.jsonl").write_text("".join(json.dumps(r)+"\n" for r in spans))
    # cache folder symlink must fail closed, even if its target is a directory.
    blocked = base/"blocked"
    blocked_args = [exe,"--clips","--output",blocked,shots[0]]
    interrupted(blocked_args,1)
    folder = next(blocked.glob(".animuse-slices-*"))
    saved = base/"outside"
    folder.rename(saved)
    target = saved/"0.mp4"
    digest = sha(target)
    folder.symlink_to(saved, target_is_directory=True)
    invoke([*blocked_args,"--resume"],2)
    check(sha(target)==digest and not list(blocked.glob("*.mp4")), "followed symlink or destroyed source")
    print("PASS settings mismatch refused before touching cache; symlink cache rejected")


if __name__ == "__main__":
    test(Path(sys.argv[1]).resolve(),Path(sys.argv[2]).resolve())
