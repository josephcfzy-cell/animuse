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
    return decoded


if __name__ == "__main__":
    if len(sys.argv) != 2 and not (len(sys.argv) == 3 and sys.argv[2] == "--dispatch"):
        raise SystemExit("usage: python3 StudioChatTests/verify_reviewed_mp4.py OUTPUT_DIRECTORY [--dispatch]")
    folder = Path(sys.argv[1])
    direct = verify(folder)
    if len(sys.argv) == 3:
        proposed = verify(folder / "dispatch")
        assert len(direct) == 15 and direct == proposed, "local vs. tool-proposed RGB or PCM differs"
        print("PASS: 576 decoded frame visits, 9 local/tool RGB pairs and 6 stereo PCM pairs identical.")
