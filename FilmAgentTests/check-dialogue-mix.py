"""Check three editable project buses against actual archived stems and the MP4."""
import array
import hashlib
import io
import json
import math
from pathlib import Path
import subprocess
import sys
import wave
import zipfile

root = Path(sys.argv[1])
samples_per_frame = 2_000
frames = 288
n = frames * samples_per_frame
decode = ["ffmpeg", "-v", "error", "-xerror", "-threads", "2", "-i", str(root / "Film.mp4")]


def s16(data):
    values = array.array("h", data)
    if sys.byteorder != "little":
        values.byteswap()
    return values


def wav(data, channels):
    with wave.open(io.BytesIO(data)) as f:
        assert (f.getnchannels(), f.getsampwidth(), f.getframerate()) == (channels, 2, 48_000)
        return s16(f.readframes(f.getnframes()))


with zipfile.ZipFile(root / "Film.animuse-pack") as z:
    assert z.testzip() is None
    p = json.loads(z.read("project.json"))
    mix = p["audioArrangement"]
    cuts = [round(row["time"] * 24) for row in p["markers"]]
    assert p["fps"] == 24 and p["duration"] == 12 and len(cuts) == 6
    tracks = [c for c in mix["clips"] if "score" not in c]
    assert len(tracks) == 2
    assert [b["name"] for b in mix["buses"]] == ["对白", "配乐", "环境"]
    published = wav(z.read("audio/" + p["audio"]["fileName"]), 2)
    assert len(published) == 2 * n
    independently_placed = [0.0] * (2 * n)
    power = [0] * ((n + 479) // 480)
    starts = []
    for stem in tracks:
        assert stem["busID"] == mix["buses"][0]["id"]
        assert stem["gain"] == 1 and not stem["muted"] and stem["trimIn"] == 0
        start = round(stem["start"] * 48_000)
        starts.append(start // samples_per_frame)
        dry = wav(z.read("mixer/" + stem["source"]["fileName"]), 1)
        assert len(dry) == 14 * samples_per_frame
        for i, x in enumerate(dry, start=start):
            power[i // 480] += x * x
            for c in range(2):
                independently_placed[2 * i + c] += x * min(1, 1 + (-1 if c == 0 else 1) * stem["pan"])
    assert starts == [cuts[2] - 6, cuts[3] - 8]

# The oracle does not use the editor's curves to predict when its stems
# should recover. Derive each phrase from the exact installed dry files.
heard = [b for b, value in enumerate(power) if value >= 480 * (32767 * .008) ** 2]
groups = [[heard[0]]]
for b in heard[1:]:
    if (b - groups[-1][-1] - 1) * 480 > 14_400:
        groups.append([])
    groups[-1].append(b)
assert len(groups) == 2
windows = [(g[0] * 480, (g[-1] + 1) * 480) for g in groups]

dialogue, music, room, solo_music, solo_room = [
    wav((root / (name + ".wav")).read_bytes(), 2)
    for name in ("Dialogue", "Music", "Room", "MusicBare", "RoomBare")
]
assert all(len(a) == len(published) for a in (dialogue, music, room, solo_music, solo_room))
voice_err = max(abs(a - b) for a, b in zip(dialogue, independently_placed))
assert voice_err < 1.1, voice_err
mix_err = max(abs(a - v - b - c) for a, v, b, c in zip(published, dialogue, music, room))
assert mix_err < 4, mix_err


def smooth(u):
    return u * u * (3 - 2 * u)


def amount(t):
    for first, last in windows:
        if first <= t < last:
            return 1
        if first - 2880 <= t < first:
            return smooth((t - first + 2880) / 2880)
        if last <= t <= last + 11520:
            return 1 - smooth((t - last) / 11520)
    return 0


envelope_err = 0.0
for sample in range(n):
    d = amount(sample)
    for j in [2 * sample, 2 * sample + 1]:
        envelope_err = max(envelope_err, abs(music[j] - (1 - .52 * d) * solo_music[j]),
                           abs(room[j] - (1 - .25 * d) * solo_room[j]))
assert envelope_err < 2.1, envelope_err
for i in [cuts[2]-1, cuts[2]+2, cuts[3]-2, cuts[3]+1]:
    assert amount(i * samples_per_frame) == 1, i
for i in [0, cuts[2] + 20, cuts[3] + 20, frames - 1]:
    assert amount(i * samples_per_frame) == 0, i

encoded = s16(subprocess.check_output(decode + ["-vn", "-ac", "2", "-ar", "48000", "-f", "s16le", "-"]))
assert 0 <= len(encoded) - len(published) <= 2048


def similarity(a, b):
    return sum(x * y for x, y in zip(a, b)) / math.sqrt(sum(x * x for x in a) * sum(y * y for y in b))


whole = similarity(published, encoded[: len(published)])
seam = []
for cut in cuts[2:4]:
    begin, end = 2 * samples_per_frame * (cut - 1), 2 * samples_per_frame * (cut + 2)
    seam.append(similarity(published[begin:end], encoded[begin:end]))
assert whole > .985 and min(seam) > .98, (whole, seam)
frame_size = 480 * 270 * 3
pict = set()
with subprocess.Popen(decode + ["-an", "-vf", "scale=480:270:flags=area", "-vsync", "0",
                                "-threads", "1", "-pix_fmt", "rgb24", "-f", "rawvideo", "-"],
                      stdout=subprocess.PIPE) as proc:
    for _ in range(frames):
        data = proc.stdout.read(frame_size)
        assert len(data) == frame_size
        pict.add(hashlib.sha256(data).digest())
    assert not proc.stdout.read(1) and proc.wait() == 0
assert len(pict) >= 273, len(pict)
print(f"PASS: {len(pict)}/{frames} decoded picture frames; J/L stems {starts}, cuts {cuts[2:4]}, "
      f"dry windows {windows}; stereo PCM16 max errors dry={voice_err:.3f}, sum={mix_err}, envelope={envelope_err:.3f} LSB; "
      f"AAC correlation whole={whole:.6f}, seams={[round(r, 6) for r in seam]}")
