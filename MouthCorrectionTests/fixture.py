"""A synthetic gate test, not a speech recognizer or a TTS sample."""
import math, struct, sys, wave
rate = 44100
# Independent rational sample oracle: exact 24000/1001 frame boundaries.
levels = [0] * 6 + [1] * 5 + [2] * 6 + [3] * 5 + [0] * 6 + [3] * 12 + [0] * 8
frames = math.ceil(len(levels) * rate * 1001 / 24000)
with wave.open(sys.argv[1], "wb") as out:
    out.setparams((1, 2, rate, 0, "NONE", "not compressed"))
    samples = bytearray()
    for i in range(frames):
        f = i * 24000 // (rate * 1001)
        a = [0, 0.08, 0.20, 0.40][levels[f]]
        # 24000/1001 * 14 cycles per frame for a clean stepped RMS ladder.
        samples.extend(struct.pack("<h", round(a * 32767 * math.sin(2*math.pi*14*i*24000/(rate*1001)))))
    out.writeframes(samples)
