#!/usr/bin/env python3
"""Independent T06 picture/PCM check. Only use with trusted local fixture HTML."""
import base64
import io
import json
import math
from pathlib import Path
import re
import struct
import subprocess
import sys
import wave
import zipfile

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Examples" / "Cinema"))
import render

proof = Path(sys.argv[1])
rate, stride = 48000, 2002  # 48 kHz / (24000 / 1001), exactly


def decode(*args):
    return subprocess.check_output(["ffmpeg", "-nostdin", "-loglevel", "error", "-threads", "1",
                                    "-filter_threads", "1", "-i", str(proof / "source.mov"), *args, "-"])


def pcm(data):
    with wave.open(io.BytesIO(data)) as stream:
        assert (stream.getnchannels(), stream.getframerate(), stream.getsampwidth()) == (2, rate, 2)
        return stream.readframes(stream.getnframes())


def estimate(signal, expected, percent):
    # Independent sine correlation (decimated for the search only). First
    # find a global peak, then sub-Hz refine and reject tape-speed artefacts.
    samples = signal[::4]
    def power(hz):
        coeff = 2 * math.cos(2 * math.pi * hz / (rate / 4))
        a = b = 0
        for value in samples:
            a, b = value + coeff * a - b, a
        return a*a + b*b - coeff*a*b
    coarse = max(range(200, 1150, 2), key=power)
    best = max((coarse + i / 10 for i in range(-25, 26)), key=power)
    assert abs(best - expected) < 2, ("pitch error", expected, best)
    assert power(best) > 100 * power(expected * abs(percent) / 100), ("not isolated", best, percent)
    return best


def gate(samples, reverse):
    # Find the sustained L/R energy swap independently of video timing;
    # return the 10 ms analysis-window center, sampled every millisecond.
    def balance(center):
        chunk = samples[center-240:center+240]
        return sum(a*a - b*b for a, b in chunk)
    changes = []
    for t in range(240, len(samples) - 240, 48):
        if (balance(t) > 0) == reverse:
            changes.append(t)
    assert changes and changes[-1] - changes[0] == 48 * (len(changes)-1)
    return changes[0]


def crop(pixels):
    return b"".join(pixels[(y*160+32)*4:(y*160+128)*4] for y in range(18, 82))


def verify(name, first, last, start, percent, ticks):
    dest = proof / name
    reverse = percent < 0
    original = stereo[first*stride*4:(last+1)*stride*4]
    if reverse:
        original = b"".join(original[k-4:k] for k in range(len(original), 0, -4))
    start_sample, count = start*stride, ticks*stride
    html = dest / "published.html"
    page, svg, info = render.extract(html)
    assert (info['fpsNumerator'], info['fpsDenominator'], info['w'], info['h']) == (24000, 1001, 160, 100)
    audio = base64.b64decode(re.search(r'src="data:audio/wav;base64,([^"]+)"', page).group(1), validate=True)
    for phase in ("edit", "published"):
        with zipfile.ZipFile(dest / (phase + ".animuse-pack")) as z:
            data = json.loads(z.read("project.json"))
            assert "pitch.mov" not in str(data)
            assert len(data['audioArrangement']['clips']) == 1
            clip = data['audioArrangement']['clips'][0]
            assert round(clip["start"]*rate) == start_sample and clip['stretchedSamples'] == count
            assert round(clip['source']['duration']*rate) == (last+1-first)*stride
            assert pcm(z.read("mixer/"+clip['source']['fileName'])) == original, ("damaged source", name)
            if phase == "edit":
                assert data["audioArrangement"]["needsRender"] and not any(x.startswith('audio/') for x in z.namelist())
            else:
                assert audio == z.read("audio/mix.wav") == (dest / "mix.wav").read_bytes()
                assert not data["audioArrangement"]["needsRender"]
    master = pcm(audio)
    assert len(master) == 26*stride*4
    assert not any(master[:start_sample*4]) and not any(master[(start_sample+count)*4:])
    conform = master[start_sample*4:(start_sample+count)*4]
    assert pcm((dest / "audition.wav").read_bytes()) == conform
    left_right = list(struct.iter_unpack("<hh", conform))
    hz = [estimate([row[k] for row in left_right], target, percent) for k, target in enumerate((440,660))]
    # Source energy swaps at frame 9, exactly halfway through both selected
    # windows. A WSOLA grain may shift the transition by at most one exposure.
    swap = gate(left_right, reverse)
    delta_ms = (swap - count//2) / 48
    assert abs(swap-count//2) < stride, ("A/V sync", name, swap, count//2)
    frames = max_error = live = 0
    for f, pixels in render.frames(html, svg, 160, 100, 1, list(range(26))):
        assert f == frames
        frames += 1
        if f < start or f >= start + ticks:
            assert not any(pixels), ("picture gate", name, f)
            continue
        source_step = (f - start) * abs(percent) // 100
        index = last - source_step if reverse else first + source_step
        target = picture[index*96*64*4:(index+1)*96*64*4]
        difference = max(abs(a-b) for a, b in zip(crop(pixels), target))
        assert difference <= 1, (name, "frame mismatch", f, index, difference)
        max_error = max(max_error, difference)
        live += 1
    assert frames == 26 and live == ticks
    print(f"PASS T06 OUTPUT: {name} {percent}%: {frames} rendered frames, {live} matched exposures, "
          f"BGRA Δmax={max_error}; source PCM exact, [{start_sample},{start_sample+count}) stereo, "
          f"peak={hz[0]:.1f}/{hz[1]:.1f} Hz, energy swap Δ={delta_ms:+.2f} ms.")


picture = decode("-map", "0:v:0", "-fps_mode", "passthrough", "-pix_fmt", "bgra", "-f", "rawvideo")
stereo = decode("-map", "0:a:0", "-ar", str(rate), "-ac", "2", "-f", "s16le")
assert len(picture) == 96*64*4*18 and len(stereo) == 18*stride*4
verify("forward", 1, 16, 3, 80, 20)
verify("reverse", 3, 14, 7, -150, 8)
