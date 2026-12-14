#!/usr/bin/env python3
"""Verify a rendered Animuse cinema acceptance clip. Needs FFmpeg and FFprobe."""
import argparse
import json
import math
import re
import subprocess
from fractions import Fraction
from pathlib import Path

p = argparse.ArgumentParser(description=__doc__)
p.add_argument("file", type=Path)
p.add_argument("--seconds", type=float, default=20.0)
p.add_argument("--cuts", nargs="*", type=float, default=[])
args = p.parse_args()
fps = 24

def run(*argv):
    return subprocess.check_output(argv, stderr=subprocess.STDOUT)

def require(condition, message):
    if not condition:
        raise SystemExit(message)

probe = json.loads(run("ffprobe", "-v", "error", "-count_frames", "-show_streams",
                       "-show_format", "-of", "json", str(args.file)))
video = [s for s in probe["streams"] if s["codec_type"] == "video"]
audio = [s for s in probe["streams"] if s["codec_type"] == "audio"]
require(len(video) == len(audio) == 1, "Expected one video and one audio stream.")
v, a = video[0], audio[0]
require((v["width"], v["height"]) == (1920, 1080), "Expected landscape 1080p.")
require(Fraction(v["avg_frame_rate"]) == fps, "Expected 24 fps.")
require((v["codec_name"], v["pix_fmt"], a["codec_name"]) == ("h264", "yuv420p", "aac"),
        "Expected H.264 4:2:0 and AAC for broad playback compatibility.")
require(int(a["sample_rate"]) == 48000 and a["channels"] == 2, "Expected 48 kHz stereo.")
require(abs(float(v["duration"]) - args.seconds) <= 1/fps, "Video duration is off.")
require(abs(float(a["duration"]) - args.seconds) <= 1/fps, "Audio duration is off.")
require(abs(float(v.get("start_time", 0)) - float(a.get("start_time", 0))) <= 1/fps,
        "Audio/video presentation start times differ.")
require(int(v["nb_read_frames"]) == round(args.seconds*fps), "Decoded video frame count is off.")
level = run("ffmpeg", "-hide_banner", "-nostdin", "-i", str(args.file), "-vn",
            "-af", "ebur128=peak=true", "-f", "null", "-").decode(errors="replace")
loudness = re.findall(r"I:\s+(-?[\d.]+) LUFS", level)
peaks = re.findall(r"Peak:\s+(-?[\d.]+) dBFS", level)
require(loudness and peaks, "Unable to measure decoded audio.")
lufs, peak = float(loudness[-1]), float(peaks[-1])
require(math.isfinite(lufs) and -36 <= lufs <= -10, f"Unexpected loudness {lufs} LUFS.")
require(math.isfinite(peak) and -20 <= peak <= -0.5, f"Unexpected true peak {peak} dBFS.")

# Decode low-resolution luma for all frames. This is a continuity check, not a visual-quality rating.
width, height = 128, 72
size = width * height
pixels = run("ffmpeg", "-v", "error", "-nostdin", "-i", str(args.file), "-an",
             "-vf", f"scale={width}:{height},format=gray", "-f", "rawvideo", "-")
require(len(pixels) == size * int(v["nb_read_frames"]), "Frame decode buffer mismatch.")
frames = [pixels[i:i+size] for i in range(0, len(pixels), size)]
def difference(left, right):
    return sum(abs(x-y) for x, y in zip(left, right))/size
edges = [round(t*fps) for t in args.cuts]
require(all(0 < n < len(frames) for n in edges) and edges == sorted(set(edges)),
        "Cuts must be in range and strictly increasing.")
for first, last in zip([0]+edges, edges+[len(frames)]):
    shot = frames[first:last]
    require(len(shot) >= fps, f"Shot at frame {first} is under one second.")
    require(len(set(shot)) >= fps//2, f"Shot at frame {first} is mostly static.")
    require(difference(shot[len(shot)//4], shot[len(shot)*3//4]) >= 0.25,
            f"Shot at frame {first} shows too little overall movement.")
delta = [round(difference(frames[n-1], frames[n]), 2) for n in edges]
print(json.dumps({"codec": "h264/aac", "size": "1920x1080", "fps": fps,
                  "duration": args.seconds, "decodedFrames": len(frames),
                  "audio": "48 kHz stereo", "loudnessLUFS": lufs, "truePeakDBFS": peak,
                  "cutPositions": edges, "cutMeanLumaChanges": delta},
                 ensure_ascii=False, indent=2))
