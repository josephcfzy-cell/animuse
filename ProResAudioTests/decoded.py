"""Independent reference: mux the production Swift PCM with real compressed
ProRes 4444 access units. This exercises storage/interchange, not AVFoundation.
"""
import json
import subprocess
import sys
from fractions import Fraction
from pathlib import Path

root = Path(sys.argv[1])
names = ("integer37", "rate120", "ntsc24", "ntsc30", "ntsc60")
w, h = 48, 32


def run(program, *args, binary=True):
    return subprocess.check_output([program, "-v", "error", *map(str, args)], text=not binary)


def metadata(url):
    return json.loads(run("ffprobe", "-show_streams", "-show_packets", "-show_data_hash", "sha256", "-of", "json", url))


def pcm(url):
    return run("ffmpeg", "-i", url, "-map", "0:a:0", "-c:a", "pcm_s16le", "-f", "s16le", "-")


def picture_bytes(url):
    return run("ffmpeg", "-i", url, "-map", "0:v:0", "-f", "rawvideo", "-pix_fmt", "rgba", "-")


videos = audio_samples = alpha_samples = 0
for title, clock in zip(names, json.loads((root / "clock.json").read_bytes()), strict=True):
    n, d, frames, count = (clock[k] for k in ["num", "den", "frames", "samples"])
    source = root / (title + ".rgba")
    first = root / (title+"-original.mov")
    voiced = root / (title+"-voiced.mov")
    muted = root / (title+"-muted.mov")
    wav = root / (title+".wav")
    buf = bytearray()
    for f in range(frames):
        x = 3 + f % 19
        for j in range(h):
            for i in range(w):
                if x <= i < x+15 and 8 <= j < 21:
                    buf.extend((210, 43, 122, (79,131,255)[(i-x)//5]))
                else:
                    buf.extend((0, 0, 0, 0))
    source.write_bytes(buf)
    run("ffmpeg", "-y", "-threads", 1, "-f", "rawvideo", "-pix_fmt", "rgba",
        "-video_size", f"{w}x{h}", "-framerate", f"{n}/{d}", "-i", source,
        "-c:v", "prores_ks", "-profile:v", 4, "-pix_fmt", "yuva444p10le", "-threads:v", 1,
        "-video_track_timescale", n, first)
    run("ffmpeg", "-y", "-i", first, "-i", wav, "-map", "0:v:0", "-map", "1:a:0", "-c", "copy",
        "-video_track_timescale", n, voiced)
    run("ffmpeg", "-y", "-i", first, "-map", "0:v:0", "-c", "copy",
        "-video_track_timescale", n, muted)
    src, out, off = (metadata(x) for x in [first, voiced, muted])
    assert len(src["streams"]) == len(off["streams"]) == 1
    assert len(out["streams"]) == 2
    vf, af = out["streams"]
    assert vf["codec_tag_string"] == "ap4h" and "yuva" in vf["pix_fmt"]
    assert Fraction(vf["time_base"]) == Fraction(1, n) and vf["duration_ts"] == frames*d
    assert (af["codec_name"], af["sample_rate"], af["channels"], af["time_base"], af["duration_ts"]) == (
        "pcm_s16le", "48000", 2, "1/48000", count)

    def signature(meta):
        return [(p["pts"], p["dts"], p["duration"], p["data_hash"]) for p in meta["packets"] if p["codec_type"] == "video"]

    assert signature(src) == signature(out) == signature(off)
    assert [x[0] for x in signature(out)] == list(range(0, frames*d, d))
    assert pcm(voiced) == wav.read_bytes()[44:]
    assert picture_bytes(first) == (decoded := picture_bytes(voiced)) == picture_bytes(muted)
    peaks = [abs(expected-actual) for expected, actual in zip(buf[3::4], decoded[3::4], strict=True)]
    assert max(peaks) <= 1, (title, max(peaks))
    assert Fraction(0) <= Fraction(frames*d, n) - Fraction(count, 48000) < Fraction(1, 48000)
    videos += frames
    audio_samples += count
    alpha_samples += len(peaks)
print(f"PASS actual ProRes 4444 MOV interchange: {videos} exact access units, {alpha_samples} alpha pixels (max 1/255), {audio_samples} exact stereo samples; muted MOV truly has no audio")
