"""Independent analytic oracle; exercise the actual animuse-render executable."""
from pathlib import Path
import sys, json, subprocess, tempfile
from PIL import Image
import numpy as np

proof = Path(sys.argv[1]).resolve()
binary = str(Path(sys.argv[2]).resolve())
with tempfile.TemporaryDirectory() as tmp:
    work = Path(tmp)
    def render(source, frame=6, fmt="tiff", ok=True):
        source = Path(source)
        folder = work / (source.stem + "-" + str(frame) + "-" + fmt)
        result = subprocess.run([binary, "--format", fmt, "--frame", str(frame),
                                 "--output", str(folder), str(source)], capture_output=True, text=True)
        assert result.returncode == (0 if ok else 1), (result.returncode, result.stderr, result.stdout)
        job = json.loads(result.stdout)
        assert job["ok"] is ok, job
        if not ok:
            assert "快门" in job["error"] and not list(folder.iterdir()), job
            return
        assert job["first"] == job["last"] == frame and job["images"] == 1
        with Image.open(folder / job["output"]) as decoded:
            return np.array(decoded.convert("RGBA"), dtype=np.int16)
    def scene(stem): return proof / (stem + ".animuse")
    images = {k:render(scene(k)) for k in
              ["sharp","shutter","grain","ahead","behind","camera","cut"]}
    render(scene("shutter"),fmt="svg",ok=False)
    # Left edge moves 576 px/s. 360 degrees at 24 fps spans 24 pixels.
    # Twelve subframe midpoints fall exactly on odd-pixel boundaries.
    starts = np.arange(133, 156, 2)
    x = np.arange(320).reshape((-1, 1))
    for name, bounds in {"sharp":[144], "shutter":starts, "camera":starts,
                         "ahead": starts + 12, "behind": starts - 12,
                         "cut":np.maximum(144, starts), "grain":[144]}.items():
        rgba = images[name]
        mask = ((x >= bounds) & (x < np.asarray(bounds) + 32)).mean(axis=1)
        expected = np.zeros((96,320),dtype=np.float64)
        expected[8:40,:] = 255 * mask
        expected[48:80,:] = 128 * mask
        assert np.max(np.abs(rgba[:,:,3]-expected)) <= 1.01, name
        assert not np.any(rgba[rgba[:,:,3] == 0]), "hidden color"
        if name != "grain":
            strong = rgba[20,:,3] >= 80
            assert np.all(np.abs(rgba[20,strong,:3]-[255,128,0]) <= 2), name
    assert np.array_equal(images["camera"],images["shutter"])
    assert not np.array_equal(images["sharp"][:,:,:3],images["grain"][:,:,:3])
    assert np.array_equal(images["sharp"][:,:,3],images["grain"][:,:,3])
    assert np.array_equal(images["shutter"], render(scene("shutter"), fmt="tga"))
    print("PASS actual CLI: TIFF ×7 + TGA; full RGBA silhouettes and cut boundaries, camera vs layer motion; SVG refusal.")
    sample = json.loads(scene("Nocturne").read_text())
    assert sample["camera"]["exposure"]["angle"] > 0
    clean = json.loads(json.dumps(sample))
    del clean["camera"]["exposure"]
    (work/"Nocturne-Sharp.animuse").write_text(json.dumps(clean))
    smooth = json.loads(json.dumps(sample))
    smooth["camera"]["exposure"]["grain"] = 0
    (work/"Nocturne-Motion.animuse").write_text(json.dumps(smooth))
    target = 24
    sharp = render(work/"Nocturne-Sharp.animuse",target)
    exposure = render(work/"Nocturne-Motion.animuse",target)
    film = render(scene("Nocturne"),target)
    assert sharp.shape == exposure.shape == film.shape
    assert np.max(np.abs(exposure[:,:,:3] - sharp[:,:,:3])) > 32
    assert np.mean(np.abs(exposure[:,:,:3] - film[:,:,:3])) > 0.25
    assert np.all(film[:,:,3] == 255)
    # The only pixels in this comparison are decoded CLI frames. No synthetic
    # image, replacement photo, retouching or post-hoc noise is used.
    triptych = np.concatenate((sharp,exposure,film),axis=0)
    Image.fromarray(triptych.astype("uint8")).save(proof/"Nocturne-Comparison.png")
    print("PASS three Nocturne frame 24 renders: sharp / motion / motion+grain; maximum motion delta",
          np.max(np.abs(exposure[:,:,:3] - sharp[:,:,:3])),
          "mean grain delta",round(float(np.mean(np.abs(exposure[:,:,:3] - film[:,:,:3]))),3))
