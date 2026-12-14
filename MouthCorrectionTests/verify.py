"""Independently decode the EXPORTED soundtrack and compare every visible child."""
import base64, csv, json, math, os, re, struct, subprocess, sys, zipfile
from pathlib import Path

out = Path(sys.argv[1]).resolve()
page_path = out / "VoiceGate.html"
source = page_path.read_text(encoding="utf-8")
audio = base64.b64decode(re.search(r'src="data:audio/wav;base64,([^"]+)"', source)[1], validate=True)
with zipfile.ZipFile(out / "VoiceGate.animuse-pack") as files:
    assert files.read("audio/voice.wav") == audio
data = json.loads(re.search(r'id="animuse-data">([^<]+)</script>', source)[1])
assert data["n"] == 49 and data["fpsNumerator"] == 24000 and data["fpsDenominator"] == 1001
raw = subprocess.run(["ffmpeg", "-loglevel", "error", "-i", "pipe:0", "-map", "0:a:0",
                      "-f", "f32le", "pipe:1"], input=audio, stdout=subprocess.PIPE, check=True).stdout
samples = struct.unpack("<%df" % (len(raw)//4), raw)
assert len(samples) == 88289
def edge(f):
    return (f * 44100 * 1001 + 23999) // 24000

rows = []
for f in range(48):
    values = samples[edge(f):edge(f+1)]
    rms = math.sqrt(sum(x*x for x in values) / len(values))
    index = 0 if rms < 0.0001 else 1 if rms < 0.1 else 2 if rms < 0.2 else 3
    active = [j for j, layer in enumerate(data["layers"][1:]) if layer["o"][f] > 0.5]
    assert active == [index], (f, rms, active)
    rows.append((f, edge(f), edge(f+1), round(rms,7), index, active[0]))
with (out / "VoiceGate.csv").open("w", newline="") as f:
    w = csv.writer(f)
    w.writerow(("project_frame", "first_sample", "end_sample_exclusive", "rms", "expected", "html_visible_child"))
    w.writerows(rows)
print("PASS FFmpeg decode: exported WAV matches pack exactly; 88,289 PCM samples, all 48 HTML exposures match RMS, no missing/duplicate children.")
if os.getenv("MOUTH_BROWSER"):
    from playwright.sync_api import sync_playwright
    with sync_playwright() as pw:
        browser = pw.chromium.launch(executable_path=os.environ["MOUTH_BROWSER"], headless=True,
                                     args=["--disable-gpu", "--disable-dev-shm-usage"])
        page = browser.new_page(viewport={"width":540, "height":540})
        errors = []
        page.on("pageerror", lambda exc: errors.append(str(exc)))
        page.goto(page_path.as_uri())
        page.click("#play")
        # Observe the unmodified app-generated player, real media clock and SVG.
        result = page.evaluate("""async () => {
            const media = document.getElementById('voice');
            const sound = document.getElementById('sound-status');
            const slots = [1,2,3,4,5].map(i => document.getElementById('L'+i));
            const rows = [];
            const begin = performance.now();
            while(performance.now()-begin < 6000) {
                await new Promise(requestAnimationFrame);
                if(!sound.hidden || media.error) throw Error('audio fallback');
                if(!media.paused && media.currentTime > 0) {
                    rows.push([media.currentTime, ...slots.map(x=>Number(getComputedStyle(x).opacity))]);
                }
                if(media.currentTime>1.92) break;
            }
            return rows;
        }""")
        assert not errors and len(result)>10, (errors, len(result))
        seen = set()
        for secs, *alpha in result:
            f = int(secs * 24000 / 1001)
            if 1 <= f < 47 and rows[f-1][4] == rows[f][4] == rows[f+1][4]:
                active = [j for j,a in enumerate(alpha) if a>0.5]
                assert active == [rows[f][4]], (secs, active, rows[f])
                seen.add(active[0])
        assert seen == {0,1,2,3} and result[-1][0] > 1.90, (seen,result[-1])
        browser.close()
    print("PASS headless Chromium: actual Play button, media time advanced, no audio fallback or JS errors; all four SVG mouth states observed.")
