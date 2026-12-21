"""Check real host-encoded outputs from ANIMUSE_STUDIO_RUN_MP4=1, independent of Swift."""
import array
import hashlib
import json
import math
from pathlib import Path
import subprocess
import sys


def run(*args):
    return subprocess.check_output(args, stdin=subprocess.DEVNULL)


def verify(folder):
    decoded = {}
    visuals = {}
    for version in (0, 1, 2):
        width, height = (224, 128) if version < 2 else (112, 64)
        frames = []
        for index in range(3):
            url = str(folder / f"take{version}-{index}.mp4")
            streams = json.loads(run("ffprobe", "-v", "error", "-show_streams", "-of", "json", url))["streams"]
            picture, = [s for s in streams if s["codec_type"] == "video"]
            sound = [s for s in streams if s["codec_type"] == "audio"]
            n = 24 if index < 2 else 48
            assert (picture["width"], picture["height"], picture["codec_name"], picture["avg_frame_rate"],
                    int(picture["nb_frames"])) == (width, height, "h264", "24/1", n)
            assert len(sound) == (1 if version < 2 else 0)
            pixels = run("ffmpeg", "-v", "error", "-i", url, "-map", "0:v:0", "-pix_fmt", "rgb24", "-f", "rawvideo", "-")
            stride = width * height * 3
            assert len(pixels) == stride * n
            assert len({pixels[i:i+stride] for i in range(0, len(pixels), stride)}) >= 20, "unexpected static clip"
            frames.append(pixels)
            decoded[version, index, "rgb"] = hashlib.sha256(pixels).digest()
            if sound:
                assert (int(sound[0]["sample_rate"]), sound[0]["channels"]) == (48000, 2)
                pcm = array.array("h")
                pcm.frombytes(run("ffmpeg", "-v", "error", "-i", url, "-map", "0:a:0", "-f", "s16le", "-"))
                decoded[version, index, "pcm"] = hashlib.sha256(pcm).digest()
                if index != 2:
                    assert len(pcm) >= 48000 * 2
                    continue
                if sys.byteorder == "big":
                    pcm.byteswap()
                assert len(pcm) >= 96000 * 2
                for idx, hz in enumerate((330, 660)):
                    p = pcm[(idx*48000 + 2400)*2:(idx*48000 + 45600)*2:2]
                    target = [math.sin(2*math.pi*hz*(k+2400)/48000) for k in range(len(p))]
                    corr = sum(a*b for a, b in zip(p, target)) / math.sqrt(sum(a*a for a in p) * sum(b*b for b in target))
                    assert corr > .98, (idx, hz, corr)
                    print(f"take={version} second={idx} expected={hz} Hz correlation={corr:.6f}")
        assert frames[0] != frames[1] and frames[0] + frames[1] == frames[2], "cut order or continuity mismatch"
        visuals[version] = frames[2]
    assert visuals[0] == visuals[1], "redo changed deterministic frames"
    print("PASS: 9 decoded views across initial, selective redo and muted 50% replay; "
          "all 288 frame visits and hard-cut pixels exact; the first clip is intentionally reused on redo.")
    # Same saved take at two scales, then a different two-shot reel whose
    # second source has a real 660 Hz track but was explicitly muted.
    for row, (version, source, audible) in enumerate([(0, 0, True), (2, 0, False), (0, 0, True),
                                                       (0, 1, False), (0, 2, True)]):
        url = str(folder / f"row{row}.mp4")
        streams = json.loads(run("ffprobe", "-v", "error", "-show_streams", "-of", "json", url))["streams"]
        picture, = [s for s in streams if s["codec_type"] == "video"]
        sound = [s for s in streams if s["codec_type"] == "audio"]
        width, height = (112, 64) if row == 1 else (224, 128)
        assert (picture["width"], picture["height"], picture["avg_frame_rate"],
                int(picture["nb_frames"])) == (width, height, "24/1", 48 if row == 4 else 24)
        pixels = run("ffmpeg", "-v", "error", "-i", url, "-map", "0:v:0", "-pix_fmt", "rgb24", "-f", "rawvideo", "-")
        decoded["row", row, "rgb"] = hashlib.sha256(pixels).digest()
        assert decoded["row", row, "rgb"] == decoded[version, source, "rgb"], f"wrong row picture {row}"
        assert len(sound) == int(audible), f"wrong track count for row {row}"
        if not audible:
            continue
        assert (int(sound[0]["sample_rate"]), sound[0]["channels"]) == (48000, 2)
        pcm = array.array("h")
        pcm.frombytes(run("ffmpeg", "-v", "error", "-i", url, "-map", "0:a:0", "-f", "s16le", "-"))
        decoded["row", row, "pcm"] = hashlib.sha256(pcm).digest()
        if sys.byteorder == "big":
            pcm.byteswap()
        assert len(pcm) >= (96000 if row == 4 else 48000) * 2
        for channel in (0, 1):
            voice = pcm[4800 + channel:91200:2]
            assert max(map(abs, voice)) > 2000
            if row == 4:
                # Leave 50 ms at both edges for AAC ringing.
                quiet = pcm[100800 + channel:187200:2]
                assert max(map(abs, quiet)) <= 8, "retained sound in muted cut"
    print("PASS: 5 per-row exports, 144 decoded frames, unchanged cuts and both muted channels checked.")
    return decoded


if __name__ == "__main__":
    if len(sys.argv) != 2 and not (len(sys.argv) == 3 and sys.argv[2] == "--dispatch"):
        raise SystemExit("usage: python3 StudioChatTests/verify_reviewed_mp4.py OUTPUT_DIRECTORY [--dispatch]")
    folder = Path(sys.argv[1])
    direct = verify(folder)
    if len(sys.argv) == 3:
        proposed = verify(folder / "dispatch")
        assert len(direct) == 23 and direct == proposed, "local vs. tool-proposed RGB or PCM differs"
        print("PASS: 864 decoded frame visits, 14 local/tool RGB pairs and 9 stereo PCM pairs identical.")
