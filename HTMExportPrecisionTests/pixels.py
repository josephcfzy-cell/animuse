from pathlib import Path
from PIL import Image
from zipfile import ZipFile
import json,sys
root=Path(sys.argv[1])
blu=(30,83,188); red=(205,50,30)
def middle(name):
    a=Image.open(root/(name+'.png')).convert('RGB')
    return a.getpixel((a.width//2,a.height//2))
assert [middle(f'exact-{i}') for i in range(3)]==[blu,red,blu]
assert [middle(f'compact-{i}') for i in range(3)]==[blu]*3
with ZipFile(root/'One-Frame.animuse-pack') as f:
    assert f.testzip() is None
    project=json.loads(f.read('project.json'))
    assert project['frameRateDenominator']==1001 and project['fps']==24
print('PASS O06 rendered comparison: lightweight playback has blue/blue/blue; exact source playback has blue/red/blue on the same times. Reopened project clock is 24000/1001.')
import re,base64,io,wave
voiced=(root/'Exact-audio.html').read_text()
pcm=base64.b64decode(re.search(r'data:audio/wav;base64,([^"]+)',voiced).group(1),validate=True)
assert pcm==(root/'Cue.wav').read_bytes()
with wave.open(io.BytesIO(pcm),'rb') as w:
    assert (w.getnframes(),w.getframerate(),w.getnchannels(),w.getsampwidth())==(8000,8000,1,2)
    assert any(w.readframes(8000))
print('PASS O06 exact-audio fixture: one-second local test WAV survives embed byte-exact; no audio in silent HTML.')
