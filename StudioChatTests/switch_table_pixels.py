"""Independent proof for the synthetic attached MohoSwitch1 dry dialogue cut."""
import base64
import io
import os
from pathlib import Path
import subprocess
import wave
import zipfile

import numpy as np
from PIL import Image
from playwright.sync_api import sync_playwright

root = Path(os.environ["ANIMUSE_VISEME_TAKE_EVIDENCE"]).resolve()
out = root / "Dat"
frames = out / "frames"
frames.mkdir(exist_ok=True)
urls = {name: (out / f"{name}.html").as_uri() for name in ("Before", "Edited")}
original = {}
with sync_playwright() as pw:
    browser = pw.chromium.launch(executable_path=os.getenv("CHROMIUM_BINARY"),
                                 args=["--disable-background-networking"])
    page = browser.new_page(viewport={"width": 120, "height": 80}, device_scale_factor=1)
    page.route("**/*", lambda r: r.continue_() if r.request.url in urls.values() else r.abort())
    errors = []
    page.on("pageerror", lambda issue: errors.append(str(issue)))
    for kind, uri in urls.items():
        page.goto(uri)
        page.evaluate("window.Animuse.pause(); document.getElementById('play').style.display='none';")
        embedded = page.locator("#voice").get_attribute("src")
        assert base64.b64decode(embedded.split(",", 1)[1]) == (out / "master.wav").read_bytes()
        for i in range(60):
            page.evaluate("f => window.Animuse.render(f)", i)
            raw = page.locator("#stage").screenshot()
            pic = np.asarray(Image.open(io.BytesIO(raw)).convert("RGB"))
            assert pic.shape == (80, 120, 3), pic.shape
            if kind == "Before":
                original[i] = pic
                continue
            assert np.array_equal(pic[:, 60:], original[i][:, 60:]), i
            if i >= 30:
                assert np.array_equal(pic, original[i]), i
            expected = ((36,104,250) if 1 <= i < 6 else
                        (250,104,36) if 6 <= i < 10 else (17,17,17))
            if i < 30:
                assert tuple(pic[40,30]) == expected, (i, pic[40,30], expected)
            (frames / f"{i:03}.png").write_bytes(raw)
    browser.close()
assert not errors, errors

with zipfile.ZipFile(out / "SwitchTable.animuse-pack") as archive:
    assert archive.read("audio/master.wav") == (out / "master.wav").read_bytes()
    for name in ("al.wav","river.wav"):
        assert archive.read("mixer/" + name) == (root / name).read_bytes()

def pcm(file):
    with wave.open(str(file), "rb") as wav:
        assert wav.getsampwidth() == 2 and wav.getframerate() == 48000
        return np.frombuffer(wav.readframes(wav.getnframes()),dtype="<i2").reshape(-1,wav.getnchannels())

packed = pcm(out / "master.wav")
oracle = np.zeros((96_000,2),dtype=np.int32)
oracle[:48_000] += pcm(root / "al.wav")
oracle[41_000:89_000] += pcm(root / "river.wav")
assert np.max(np.abs(oracle-packed)) <= 2

movie = out / "proof.mp4"
subprocess.run(["ffmpeg","-v","error","-y","-framerate","30000/1001","-i",str(frames / "%03d.png"),
                "-i",str(out / "master.wav"),"-c:v","libx264","-pix_fmt","yuv420p","-c:a","aac","-b:a","192k",
                str(movie)],check=True)
rgb = subprocess.check_output(["ffmpeg","-v","error","-i",str(movie),"-map","0:v:0",
                               "-pix_fmt","rgb24","-f","rawvideo","-"])
decoded = np.frombuffer(rgb,dtype=np.uint8).reshape(-1,80,120,3)
assert len(decoded) == 60
for i in range(1,10):
    expected = np.array((36,104,250) if i < 6 else (250,104,36))
    assert np.max(np.abs(decoded[i,40,30].astype(np.int16)-expected)) <= 12, i
audio = subprocess.check_output(["ffmpeg","-v","error","-i",str(movie),"-map","0:a:0","-f","f32le","-"])
master = np.frombuffer(audio,dtype="<f4").reshape(-1,2)[:96_000]
r = np.corrcoef(master[:,0],packed[:,0])[0,1]
assert master.shape == (96_000,2) and r > .99
print(f"PASS DAT 120 Chromium and 60 decoded 29.97 fps frames, selected lips only; "
      f"two original dry stems archived, 192000 PCM values independently sampled, AAC r={r:.6f}")
