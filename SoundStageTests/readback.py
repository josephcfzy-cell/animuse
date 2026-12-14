"""Independent reader: rendered PCM, exported editable automation and dry vs printed packages."""
import array
import json
import math
import sys
import wave
import zipfile
from pathlib import Path

root = Path(sys.argv[1])
wav = root / 'Tide.wav'
with wave.open(str(wav), 'rb') as stream:
    assert (stream.getnchannels(), stream.getframerate(), stream.getsampwidth(), stream.getnframes()) == (2, 48000, 2, 384384)
    samples = array.array('h', stream.readframes(384384))
    if sys.byteorder != 'little':
        samples.byteswap()
assert len(samples) == 768768 and max(map(abs, samples)) <= 32113
assert samples[::2] != samples[1::2]
rms = [math.sqrt(sum(float(n * n) for n in samples[c::2])/384384) / 32768 for c in (0, 1)]
assert min(rms) > .02
with zipfile.ZipFile(root/'Tide.animuse-pack') as dry, zipfile.ZipFile(root/'Tide-Printed.animuse-pack') as final:
    assert dry.testzip() is None and final.testzip() is None
    assert dry.namelist() == ['project.json'] and set(final.namelist()) == {'project.json', 'audio/Tide.wav'}
    assert final.read('audio/Tide.wav') == wav.read_bytes()
    draft = json.loads(dry.read('project.json'))
    printed = json.loads(final.read('project.json'))
    assert 'audio' not in draft and printed['audio']['fileName'] == 'Tide.wav'
    clips = draft['audioArrangement']['clips']
    assert clips == printed['audioArrangement']['clips'] and len(clips) == 5
    assert [c['score']['kind'] for c in clips] == ['felt', 'strings', 'pulse', 'rain', 'surf']
    assert [c['score']['frames'] for c in clips] == [round(n*1001*48000/30000) for n in (240,210,120,80,240)]
with zipfile.ZipFile(root/'Dial-Rehearsal.animuse-pack') as take:
    assert take.testzip() is None and take.namelist() == ['project.json']
    project = json.loads(take.read('project.json'))
    assert project['controllerDial']['input'] == 'rightY' and project['controllerDial']['button'] == 'RB'
    assert project['microphoneDial']['input'] == 'level' and project['microphoneDial']['threshold'] == -60
    assert len(project['actions']) == 3
print('PASS independent WAV and ZIP readback: 8.008 s stereo, normalized RMS {:.5f}/{:.5f}, peak {:.5f}, embedded master byte-identical, 5 editable recipes + 2 bindings'.format(*rms,max(map(abs,samples))/32768))
