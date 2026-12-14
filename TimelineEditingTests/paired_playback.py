"""Read the retimed movie and published native mix through independent decoders.
Usage: python3 -B TimelineEditingTests/paired_playback.py source_L22 result_L22 [--controller]
Input must be locally generated test output, not a foreign project with arbitrary JS.
"""
import base64, hashlib, io, json, re, struct, subprocess, sys, wave, zipfile
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'Examples'/'Cinema'))
import render

original, proof = map(Path,sys.argv[1:3])
controller = '--controller' in sys.argv[3:]

def source(*args):
    return subprocess.check_output(['ffmpeg','-loglevel','error','-threads','1','-filter_threads','1','-i',str(original/'source.mov'),*args,'-'])

def unpack(folder, stem):
    with zipfile.ZipFile(folder/(stem+'.animuse-pack')) as z:
        assert z.testzip() is None
        p = json.loads(z.read("project.json"))
        files = {k:z.read(k) for k in z.namelist() if k!="project.json"}
        return p, files

def pcm(blob):
    with wave.open(io.BytesIO(blob)) as f:
        assert (f.getframerate(),f.getsampwidth(),f.getnchannels()) == (48000,2,2)
        return f.readframes(f.getnframes())

def lane(p):
    return next(l["stageLane"]["video"] for l in p["layers"] if "video" in l.get("stageLane",{}))

def crop(pix):
    return b''.join(pix[(y*160+32)*4:(y*160+128)*4] for y in range(18,82))

src = source('-map','0:v:0','-fps_mode','passthrough','-pix_fmt','bgra','-f','rawvideo')
raw = source('-map','0:a:0','-ar','48000','-ac','2','-f','s16le')
assert len(src) == 18*96*64*4 and len(raw)==18*2002*4
before, files = unpack(original,"sound-reverse")
p, published = unpack(proof,"T11-finished")
after = lane(p)
assert before["assets"] == p["assets"] and lane(before)["playback"] == after["playback"]
assert lane(before)["span"]["start"] == 8*1001/24000 and after["span"]["start"] == 3*1001/24000
assert after["span"]["end"] == 19*1001/24000
clip, = p["audioArrangement"]["clips"]
assert clip["start"] == after["span"]["start"] and clip["id"] == after["playback"]["window"]["sound"]
key = 'mixer/'+clip["source"]["fileName"]
assert published[key] == files[key]
assert hashlib.sha256(published[key]).hexdigest() == after["playback"]["window"]["soundStamp"]["sha256"]
frame = 2002
stem = pcm(files[key])
wav = published["audio/T11-master.wav"]
assert wav == (proof/'T11-master.wav').read_bytes()
master=pcm(wav)
assert len(master)==26*frame*4 and not any(master[:3*frame*4]) and not any(master[19*frame*4:])
even = raw[5*frame*4:13*frame*4]
for i in range(8*frame):
    offset = (8*frame-1-i)*4
    assert stem[i*8:i*8+4] == even[offset:offset+4]
err=max(abs(x[0]-y[0]) for x,y in zip(struct.iter_unpack('<h',stem),struct.iter_unpack('<h',master[3*frame*4:19*frame*4])))
assert err<=1
for i in range(8):
    lo=(3+i*2)*frame*4
    values=list(struct.iter_unpack('<hh',master[lo:lo+frame*8]))
    assert max(range(len(values)),key=lambda j:values[j][0]) == 2*(2001-160)
    assert min(range(len(values)),key=lambda j:values[j][1]) == 2*(2001-350)
page=proof/"T11-finished.html"
text, svg, info = render.extract(page)
assert (info['n'],info['w'],info['h'],info['fpsNumerator'],info['fpsDenominator']) == (27,160,100,24000,1001)
assert base64.b64decode(re.search(r'src="data:audio/wav;base64,([^"]+)"',text)[1],validate=True) == wav
frames = list(render.frames(page,svg,160,100,1,list(range(26))))
assert len(frames)==26
peak=0
for n,(f,pixels) in enumerate(frames):
    assert f==n
    if 3 <= f < 19:
        k=12-(f-3)//2
        ideal=src[k*96*64*4:(k+1)*96*64*4]
        peak=max(peak,max(abs(x-y) for x,y in zip(ideal,crop(pixels))))
    else: assert not any(pixels)
    if controller:
        raw_svg=(proof/f'T11-frame-{f}.svg').read_text()
        if 'id="cam"' not in raw_svg:
            pos=raw_svg.index('>',raw_svg.index('<svg'))+1
            raw_svg=raw_svg[:pos]+'<g id="cam">'+raw_svg[pos:]
            raw_svg=raw_svg.replace('</svg>','</g></svg>')
        render.setup(raw_svg,160,100)
        _,direct=render.frame(json.dumps([f,{}]))
        assert direct==pixels,f
assert peak<=1
print(f"PASS T11 published output: MOV -> HTML, 26 frames, 98304 active pixels, max channel error {peak}; 52052 stereo frames, 16 pulse peaks on correct samples; max PCM16 error {err}.")
if controller:
    for name,start,verb in [("linked16",10,"移动联动组"),("paired16",3,"移动音画")]:
        projects=[]
        for route in ["chat","advanced"]:
            title=name+'-'+route
            target, sources=unpack(proof,title)
            assert sources==files and "audio" not in target
            mix=target["audioArrangement"]
            assert mix["needsRender"]==True and mix["clips"][0]["start"]==lane(target)["span"]["start"]==start*1001/24000
            receipt=json.loads((proof/(title+".receipt.json")).read_text())
            assert receipt["state"]=="committed_in_document" and receipt["tools"]==["sequence_layer"]
            review=(proof/(title+".review.txt")).read_text()
            assert verb in review and "电影原声 1" in review and "待应用混音" in review
            projects.append(target)
        assert projects[0]==projects[1]
    print("PASS T11 AI file proof: four controller receipts and editable packs, 26 SVG pixels frames equal HTML; paired=3 and linked=10, no authorization to auto-publish.")
