#!/usr/bin/env python3
"""Independent check of MOV->Animuse->pack/HTML/SVG plus measured waveform timestamps."""
import base64, io, json, re, struct, subprocess, sys, wave, zipfile
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'Examples'/'Cinema'))
import render

proof = Path(sys.argv[1])
def decode(*args):
    return subprocess.check_output(['ffmpeg','-loglevel','error','-threads','1','-filter_threads','1','-i',str(proof/'source.mov'),*args,'-'])
source = decode('-map','0:v:0','-fps_mode','passthrough','-pix_fmt','bgra','-f','rawvideo')
samples = decode('-map','0:a:0','-ar','48000','-ac','2','-f','s16le')
assert len(source)==96*64*4*18 and len(samples)==18*2002*4
def pcm(blob):
    with wave.open(io.BytesIO(blob)) as stream:
        assert (stream.getnchannels(),stream.getframerate(),stream.getsampwidth()) == (2,48000,2)
        return stream.readframes(stream.getnframes())
def stem(label):
    with zipfile.ZipFile(proof/(label+'.animuse-pack')) as z:
        data = json.loads(z.read('project.json'))
        assert 'fixture.mov' not in str(data)
        track = data['audioArrangement']['clips'][0]['source']['fileName']
        return pcm(z.read('mixer/'+track))
assert stem("sound-import") == samples[3*2002*4:15*2002*4]
backwards = stem("sound-reverse")
assert len(backwards)==16*2002*4 and backwards == stem("published")
# All integer positions of 50% speed should remain bit exact in a windowed
# sinc reconstruction, and retain the original left/right channel order.
data = samples[5*2002*4:13*2002*4]
for i in range(8*2002):
    off = (8*2002-1-i)*4
    assert data[off:off+4] == backwards[i*8:i*8+4], ("PCM mismatch",i)
html = proof/'published.html'
page, svg, info = render.extract(html)
assert (info['fpsNumerator'],info['fpsDenominator'],info['w'],info['h'],info['n']) == (24000,1001,160,100,27)
audio = base64.b64decode(re.search(r'src="data:audio/wav;base64,([^"]+)"',page).group(1),validate=True)
with zipfile.ZipFile(proof/'published.animuse-pack') as z:
    assert audio == z.read('audio/reverse-mix.wav') == (proof/'reverse-mix.wav').read_bytes()
master = pcm(audio)
assert len(master)==26*2002*4 and not any(master[:8*2002*4]) and not any(master[24*2002*4:])
errors = []
for k in range(8):
    raw = master[(8+2*k)*2002*4:(10+2*k)*2002*4]
    values = list(struct.iter_unpack('<hh',raw))
    left = max(range(len(values)),key=lambda i: values[i][0])
    right = min(range(len(values)),key=lambda i: values[i][1])
    assert left == 2*(2001-160) and right == 2*(2001-350), (left,right)
    errors.append(abs(4000+(12-k)*600-values[left][0]))
    errors.append(abs(-13500+(12-k)*500-values[right][1]))
assert max(errors)<=1
def crop(pixels):
    return b''.join(pixels[(y*160+32)*4:(y*160+128)*4] for y in range(18,82))
count,live,delta,svg_count = 0,0,0,0
for f, pixels in render.frames(html,svg,160,100,1,list(range(26))):
    assert f == count
    count += 1
    if not 8 <= f < 24:
        assert not any(pixels), ('gate',f)
    else:
        k = 12-(f-8)//2
        expected = source[k*96*64*4:(k+1)*96*64*4]
        error = max(abs(a-b) for a,b in zip(crop(pixels),expected))
        assert error <= 1, ('pixels',f,k,error)
        live += 1
        delta = max(delta,error)
    still = proof/f'frame-{f}.svg'
    if still.exists():
        # StandaloneSVG may wrap geometry or clip paths in extra groups.
        # Evaluate it with the same native librsvg decoder, independent of JS.
        raw = still.read_text()
        if 'id="cam"' not in raw:
            raw = raw[:raw.index('>',raw.index('<svg'))+1]+'<g id="cam">'+raw[raw.index('>',raw.index('<svg'))+1:]
            raw = raw.replace('</svg>','</g></svg>')
        render.setup(raw,160,100)
        _,direct = render.frame(json.dumps([f,{}]))
        assert direct == pixels,('SVG differs from HTML',f)
        svg_count += 1
assert (count,live,svg_count) == (26,16,6)
text = (f"PASS: MOV 18 pictures at 24000/1001 + stereo PCM16 48 kHz. "
        f"26 HTML runtime frames incl. {live} visible, {live*96*64} visible pixels, max channel error {delta}/255; "
        f"{svg_count} matching SVG renders. 24,024 original PCM frames exact; 16,016 reverse integer positions exact; "
        f"16 stereo pulse peaks on exact samples, amplitude max error {max(errors)} LSB; "
        f"52,052-frame mix identical in pack and HTML. Host FFmpeg decoder, not AVFoundation.")
print(text)
(proof/'pixel-audio-check.txt').write_text(text+'\n')
