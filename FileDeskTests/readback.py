"""Independent readback of a fresh Swift package and its restored project."""
import io, json, plistlib, sys, wave, zipfile
from pathlib import Path
root = Path(sys.argv[1])
with (Path("Animuse") / "Info.plist").open("rb") as f:
    assert plistlib.load(f)["UIApplicationSceneManifest"]["UIApplicationSupportsMultipleScenes"] is True
before = json.loads((root / "Before.animuse").read_bytes())
after = json.loads((root / "Restored.animuse").read_bytes())
with zipfile.ZipFile(root / "Archive.animuse-pack") as z:
    assert z.testzip() is None
    assert sorted(z.namelist()) == ["audio/独白.wav","project.json"]
    assert all(entry.compress_type == zipfile.ZIP_STORED for entry in z.infolist())
    assert json.loads(z.read("project.json")) == before
    voice = z.read("audio/独白.wav")
    assert voice == (root / "Voice.wav").read_bytes()
    with wave.open(io.BytesIO(voice),"rb") as w:
        assert (w.getframerate(),w.getnframes(),w.getnchannels()) == (8000,800,1)
        assert len(set(w.readframes(800))) > 1
assert before["frameRateDenominator"] == after["frameRateDenominator"] == 1001
assert before["layers"] == after["layers"]
new = after["audio"]["fileName"]
assert new != before["audio"]["fileName"]
assert all(clip["source"]["fileName"] == new for clip in after["audioArrangement"]["clips"])
print("Independent ZIP/CRC, actual PCM, JSON references, frame clock and scene manifest: PASS")
