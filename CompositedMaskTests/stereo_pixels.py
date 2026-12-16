"""Run animuse-stereo from native project packs and verify each optical eye."""
import io
import json
import math
from pathlib import Path
import subprocess
import sys
import zipfile

import numpy as np
from PIL import Image

SCENES = Path(sys.argv[1]).resolve()
CLI = Path(sys.argv[2]).resolve()
OUT = Path(sys.argv[3]).resolve()
OUT.mkdir(parents=True, exist_ok=True)
W, H = 160, 96
UNITS = 20 * math.tan(math.pi / 6) / W
FOCAL = W / (2 * math.tan(math.pi / 6))
BASELINE, CONVERGENCE = 380, 9


def screen_to_sheet(x, y, frame, depth, pinhole, eye):
    cx, cy, zoom = 80 + 7 * frame / 12, 48, 1.1 + 0.12 * frame / 12
    offset = eye * BASELINE / 2000
    px, py = (x - W / 2) / zoom, (y - H / 2) / zoom
    if not pinhole:
        shift = FOCAL * offset * (1 / CONVERGENCE - 1 / depth)
        scale = 1 + 0.95 * (10 / depth - 1)
        return cx + (px - shift) / scale, cy + py / scale

    # Off-axis eye origin moves along camera-right. Principal point shifts
    # independently by focal/convergence. Rays then meet each separate Z.
    yaw = math.radians(-4 + 16 * frame / 12)
    c, s = math.cos(yaw), math.sin(yaw)
    eye_x, eye_z = cx + offset*c/UNITS, -offset*s
    u, v = px/FOCAL - offset/CONVERGENCE, py/FOCAL
    dz = c - u*s
    ray = (depth - eye_z) / (UNITS * dz)
    return eye_x + ray*(s+u*c), cy + ray*v


def oracle(x, y, f, pinhole, eye):
    def enters(depth, x1, y1, x2, y2):
        sx,sy = screen_to_sheet(x,y,f,depth,pinhole,eye)
        return x1 <= sx < x2 and y1 <= sy < y2

    slide = 8*f/12
    a1 = 0.6 * enters(8,34+slide,27,84+slide,75)
    a2 = 0.4 * enters(14,54,31,112,74)
    group_a = (1-(1-a1)*(1-a2)) * 0.5 * 0.8 * enters(12,47,19,117,80)
    group_b = group_a * .9 * enters(12,35,20,120,88) * .8 * .75 * enters(13,48,28,121,78)
    return group_b * .9 * .75 * enters(9,10,12,150,93) * 255


def run(scene, output, *args, denied=False, baseline=BASELINE):
    receipt = subprocess.run([str(CLI),str(scene),str(output),
                              "--baseline",str(baseline),"--convergence",str(CONVERGENCE),*args],
                             capture_output=True,text=True)
    if denied:
        assert receipt.returncode == 2 and not output.exists(),(receipt,output)
        return
    assert receipt.returncode == 0,receipt.stderr
    return json.loads(receipt.stdout)


def image(archive, eye, frame, channel=""):
    path = f"{eye}/{channel + '/' if channel else ''}frame_{frame:08}.tiff"
    with zipfile.ZipFile(archive) as z:
        return np.asarray(Image.open(io.BytesIO(z.read(path))).convert("RGBA"),dtype=np.int16)


def safe_oracle_pixels(frame, pinhole, eye):
    for y in range(3,H,3):
        for x in range(3,W,3):
            alpha = oracle(x+.5,y+.5,frame,pinhole,eye)
            # Do not compare antialias output across different edge kernels.
            if any(oracle(x+.5+dx,y+.5+dy,frame,pinhole,eye)!=alpha
                   for dx in (-2,0,2) for dy in (-2,0,2)):
                continue
            yield x,y,alpha


samples = positive = changed = isolated = 0
peak = movie_peak = 0.
for mode, pinhole in (("parallel",False),("pinhole",True)):
    scene = OUT / f"{mode}.animuse"
    with zipfile.ZipFile(SCENES/f"projected-{mode}.animuse-pack") as p:
        source = p.read("project.json")
    scene.write_bytes(source)

    pair = OUT / f"{mode}-pair.zip"
    receipt = run(scene,pair,"--layout","pair","--channels","--transparent","--range","0:12")
    assert receipt["images"] == 130 and receipt["fps"] == [24,1],receipt
    with zipfile.ZipFile(pair) as z:
        meta = json.loads(z.read("stereo.json"))
        assert (meta["baselineMM"],meta["convergenceM"],meta["swapEyes"]) == (BASELINE,CONVERGENCE,False)
    for frame in (0,6,12):
        masks = [image(pair,side,frame) for side in ("left","right")]
        changed += np.count_nonzero(masks[0][:,:,3]!=masks[1][:,:,3])
        for eye, side, pixels, other in zip((-1,1),("left","right"),masks,masks[::-1]):
            assert pixels.shape == (H,W,4)
            alpha_plate = image(pair,side,frame,"A")
            assert np.array_equal(alpha_plate[:,:,0],pixels[:,:,3]),(mode,side,frame,"A channel mismatch")
            for x,y,target in safe_oracle_pixels(frame,pinhole,eye):
                r,g,b,a = pixels[y,x]
                peak = max(peak,abs(a-target))
                assert abs(a-target) <= 4,(mode,frame,side,x,y,a,target)
                samples += 1
                if target > 4:
                    assert r >= 252 and g <= 3 and b <= 3,(mode,frame,side,x,y,pixels[y,x])
                    positive += 1
            # Measure dual-eye interior differences at pixel-dense slices.
            # Each eye must stay on its own plateau even one pixel around
            # this point: this cannot be explained by edge AA or a translated
            # copy of a center matte applied to both eyes.
            for y in range(3,H-3):
                for x in range(3,W-3):
                    center = oracle(x+.5,y+.5,frame,pinhole,eye)
                    opposite = oracle(x+.5,y+.5,frame,pinhole,-eye)
                    if abs(center-opposite) < 6:
                        continue
                    if any(oracle(x+.5+dx,y+.5+dy,frame,pinhole,eye)!=center or
                           oracle(x+.5+dx,y+.5+dy,frame,pinhole,-eye)!=opposite
                           for dx in (-1,0,1) for dy in (-1,0,1)):
                        continue
                    alpha, paired = pixels[y,x,3], other[y,x,3]
                    assert abs(alpha-center) <= 4 and abs(paired-opposite) <= 4
                    assert abs(alpha-paired) >= 6,(mode,frame,eye,x,y,alpha,paired,center,opposite)
                    isolated += 1

    zero = OUT / f"{mode}-zero.zip"
    run(scene,zero,"--layout","pair","--transparent","--range","6:6",baseline=0)
    assert np.array_equal(image(zero,"left",6),image(zero,"right",6)), "zero baseline must give identical eyes"
    assert not np.array_equal(image(pair,"left",6),image(pair,"right",6)), "nonzero baseline must remain distinguishable"

    swap = OUT / f"{mode}-swapped.zip"
    run(scene,swap,"--layout","pair","--swap","--transparent","--range","6:6")
    assert all(np.array_equal(image(swap,new,6),image(pair,old,6)) for new,old in (("left","right"),("right","left")))

    join = OUT / f"{mode}-sbs.zip"
    run(scene,join,"--layout","sideBySide","--transparent","--range","6:6")
    assert np.array_equal(image(join,"sideBySide",6),np.concatenate([image(pair,"left",6),image(pair,"right",6)],axis=1))
    top = OUT / f"{mode}-top.zip"
    run(scene,top,"--layout","topBottom","--transparent","--range","6:6")
    assert np.array_equal(image(top,"topBottom",6),np.concatenate([image(pair,"left",6),image(pair,"right",6)],axis=0))
    originals = [image(pair,eye,6) for eye in ("left","right")]
    for layout in ("rows","columns","checker","anaglyph"):
        tiles = OUT / f"{mode}-{layout}.zip"
        run(scene,tiles,"--layout",layout,"--transparent","--range","6:6")
        actual = image(tiles,layout,6)
        if layout == "anaglyph":
            mask = np.maximum(originals[0][:,:,3],originals[1][:,:,3])
            assert np.array_equal(actual[:,:,3],mask)
            r = np.round(255 * originals[0][:,:,3] / np.maximum(mask,1))
            # Anaglyph uses each eye's premultiplied red, not straight RGB.
            # Compare only tiny plate quantization, including eye-only edges.
            assert np.max(abs(actual[:,:,0]-r)) <= 1
            assert np.max(actual[:,:,1:3]) == 0
        else:
            y,x = np.indices((H,W))
            right = ((y if layout=="rows" else x if layout=="columns" else x+y)%2 == 1)
            assert np.array_equal(actual,np.where(right[:,:,None],originals[1],originals[0]))

    silent = OUT / f"{mode}-sbs.mov"
    receipt = run(scene,silent,"--layout","sideBySide","--range","0:12")
    assert (receipt["images"],receipt["width"],receipt["height"],receipt["fps"]) == (13,2*W,H,[24,1])
    data = subprocess.check_output(["ffmpeg","-v","error","-i",str(silent),
                                    "-f","rawvideo","-pix_fmt","rgb24","-"])
    movie = np.frombuffer(data,dtype=np.uint8).reshape(13,H,W*2,3).astype(np.int16)
    for frame in (0,6,12):
        for index,eye in enumerate((-1,1)):
            for x,y,target in safe_oracle_pixels(frame,pinhole,eye):
                r,g,b = movie[frame,y,index*W+x]
                error = max(abs(r-target),g,b)
                movie_peak = max(movie_peak,error)
                assert error <= 8,(mode,frame,eye,x,y,movie[frame,y,index*W+x],target,error)

    incompatible = json.loads(source)
    # Save this lens OFF: the project loads as legal flat art. Requesting
    # stereo then enables it and must reject in delivery preflight.
    incompatible["camera"]["multiplane"]["enabled"] = False
    incompatible["camera"]["multiplane"]["aperture"] = 8
    incompatible["camera"]["multiplane"]["photoDefocus"] = {"focalMM":50, "fNumber":4, "sensorMM":36}
    bad = OUT / f"{mode}-defocus.animuse"
    bad.write_text(json.dumps(incompatible),encoding="utf-8")
    run(bad,OUT/f"{mode}-no-defocus.zip","--layout","pair","--range","0:1",denied=True)
    assert scene.read_bytes() == source,"the command must not rewrite the source"

assert samples > 10_000 and positive > 1_000 and changed > 600 and isolated > 40,(samples,positive,changed,isolated)
print(f"PASS {samples} independent per-eye alpha samples ({positive} visible), "
      f"{changed} left-vs-right alpha pixels, {isolated} calibrated distinct-eye interiors, "
      f"TIFF peak {peak:.3f}/255, decoded MOV peak {movie_peak:.3f}/255, all layout checks, swaps and zero-eye control")
