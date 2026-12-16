"""Independent saved-project export/PCM check, using only a synthetic fixture.

Run the StudioChatTests host with ANIMUSE_VISEME_TAKE_EVIDENCE set, then run
this file with the same environment. Requires local Chromium, Pillow,
Playwright, NumPy, FFmpeg and FFprobe. Does not call a provider.
"""
import base64
import io
import json
import os
from pathlib import Path
import subprocess
import wave
import zipfile

import numpy as np
from PIL import Image
from playwright.sync_api import sync_playwright

out = Path(os.environ["ANIMUSE_VISEME_TAKE_EVIDENCE"]).resolve()
frames = out / "frames"
frames.mkdir(exist_ok=True)
locations = {mode: (out / f"{mode}.html").as_uri() for mode in ("Before", "Edited")}
expected = {}
with sync_playwright() as playwright:
    browser = playwright.chromium.launch(
        executable_path=os.getenv("CHROMIUM_BINARY"),
        args=["--disable-background-networking"],
    )
    page = browser.new_page(viewport={"width": 120, "height": 80}, device_scale_factor=1)
    page.route("**/*", lambda r: r.continue_() if r.request.url in locations.values() else r.abort())
    errors = []
    page.on("pageerror", lambda issue: errors.append(str(issue)))
    for mode, uri in locations.items():
        page.goto(uri)
        page.evaluate("window.Animuse.pause(); document.getElementById('play').style.display='none';")
        embedded = page.locator("#voice").get_attribute("src")
        assert base64.b64decode(embedded.split(",", 1)[1]) == (out / "master.wav").read_bytes()
        for i in range(48):
            page.evaluate("frame => window.Animuse.render(frame)", i)
            data = page.locator("#stage").screenshot()
            img = np.asarray(Image.open(io.BytesIO(data)).convert("RGB"))
            assert img.shape == (80, 120, 3), img.shape
            if mode == "Before":
                expected[i] = img
                continue
            assert np.array_equal(img[:, 60:], expected[i][:, 60:]), f"other actor changed at {i}"
            if i not in range(3, 15):
                assert np.array_equal(img, expected[i]), f"outside reviewed cut changed at {i}"
            if 3 <= i < 12:
                color = (36, 104, 250) if i < 7 else (250, 104, 36)
                count = (img[:, :60] == color).all(axis=2).sum()
                assert count > (285 if i < 7 else 95), (i, color, count)
            if 12 <= i < 15:
                assert np.array_equal(img, expected[i]), f"closed drawing no longer correct at {i}"
            (frames / f"{i:03}.png").write_bytes(data)
    browser.close()
assert not errors, errors

def read_pcm(path):
    with wave.open(str(path), "rb") as wav:
        assert wav.getsampwidth() == 2 and wav.getframerate() == 48000
        return np.frombuffer(wav.readframes(wav.getnframes()), dtype="<i2").reshape(-1, wav.getnchannels())

with zipfile.ZipFile(out / "Edited.animuse-pack") as pack:
    for item in ("al.wav", "river.wav"):
        assert pack.read("mixer/" + item) == (out / item).read_bytes()
    assert pack.read("audio/master.wav") == (out / "master.wav").read_bytes()
master = read_pcm(out / "master.wav")
oracle = np.zeros((96000, 2), dtype=np.int16)
oracle[5203:35204] = read_pcm(out / "al.wav")[2401:32402]
oracle[41000:89000] = read_pcm(out / "river.wav")
np.testing.assert_array_equal(master, oracle)

# The only film encoding here is an independent oracle over the application
# export PNGs and exact embedded master, not a replacement for native output.
movie = out / "proof.mp4"
subprocess.run(["ffmpeg", "-v", "error", "-y", "-framerate", "24000/1001",
                "-i", str(frames / "%03d.png"), "-i", str(out / "master.wav"),
                "-c:v", "libx264", "-pix_fmt", "yuv420p", "-c:a", "aac", "-b:a", "192k", str(movie)], check=True)
probe = json.loads(subprocess.check_output(["ffprobe", "-v", "error", "-show_streams",
                                           "-of", "json", str(movie)]))
video, audio = probe["streams"]
assert (video["avg_frame_rate"], int(video["nb_frames"]), audio["sample_rate"], audio["channels"]) == (
    "24000/1001", 48, "48000", 2
)
pictures = subprocess.check_output(["ffmpeg", "-v", "error", "-i", str(movie),
                                    "-map", "0:v:0", "-pix_fmt", "rgb24", "-f", "rawvideo", "-"])
pixels = np.frombuffer(pictures, dtype=np.uint8).reshape(-1, 80, 120, 3)
assert len(pixels) == 48, len(pixels)
for i in range(3, 12):
    expected_color = np.array((36, 104, 250) if i < 7 else (250, 104, 36))
    assert np.max(np.abs(pixels[i, 40, 30].astype(np.int16) - expected_color)) <= 12, i
decoded = subprocess.check_output(["ffmpeg", "-v", "error", "-i", str(movie),
                                   "-map", "0:a:0", "-f", "f32le", "-"])
dec = np.frombuffer(decoded, dtype="<f4").reshape(-1, 2)
n = min(len(dec), len(master))
correlation = np.corrcoef(dec[:n, 0], master[:n, 0])[0, 1]
assert n == 96000 and correlation > 0.99, (n, correlation)
print(f"PASS 96 Chromium frames, unedited frames and second role pixel-exact; 48 decoded {video['avg_frame_rate']} pictures, "
      f"192,000 exact archived master samples, AAC correlation {correlation:.6f}")
