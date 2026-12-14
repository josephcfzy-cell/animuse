from pathlib import Path
from PIL import Image
import json,sys,subprocess
root=Path(sys.argv[1]).resolve()
here=Path(__file__).resolve().parent
sys.path.insert(0,str(here.parent/'Examples'/'Cinema'))
import render
clock=json.loads((root/'clock.json').read_bytes())
f=clock['cut']; interval=1000*clock['denominator']/clock['numerator']
times=[(f-1)*interval+0.008,f*interval-0.008,f*interval+0.008,(f+1)*interval+0.008]
blue=(30,83,188); red=(205,50,30)
for kind,expected in [('Exact',[blue,blue,red,blue]),('Compact',[blue]*4)]:
    html=root/(kind+'.html')
    _,svg,data=render.extract(html)
    assert data['fpsNumerator']==24000 and data['fpsDenominator']==1001 and data['d']==clock['s']
    render.setup(svg,192,96)
    raw=subprocess.check_output(['node',str(here/'exact-tick.cjs'),str(html),*map(str,times)])
    found=[]
    for line in raw.splitlines():
        i,pixels=render.frame(line)
        im=Image.frombytes('RGBA',(192,96),pixels,'raw','BGRA')
        found.append(im.getpixel((96,48))[:3])
        if i in [0,2,3]:
            im.save(root/(kind.lower()+'-'+str({0:0,2:1,3:2}[i])+'.png'))
    assert found==expected,(kind,found,expected)
print(f'PASS O06 production JS playback clock + SVG raster: F{f} light lost in compact; exact is blue before, red on, blue after; no premature reveal at -8 us.')
