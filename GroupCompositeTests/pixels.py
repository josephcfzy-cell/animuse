"""Execute the real player runtime against a second, static SVG output path.
GROUP_BROWSER=/path/to/chromium adds headless real-browser screenshots."""
from pathlib import Path
import io, os, sys, json
from PIL import Image
sys.path.insert(0, str(Path(__file__).resolve().parents[1]/'Examples'/'Cinema'))
import render

root = Path(sys.argv[1]).resolve()
frames = {'isolated':[0], 'pass':[0], 'nested':[0], 'stencil':[0,6,12], 'child':[0], 'modes':[0]}
opaque = [(196,82,132),(42,45,100),(208,178,226),(250,223,255),(54,82,132),
          (196,141,194),(83,100,196),(162,91,196),(88,118,195),(234,208,255),
          (0,0,137),(142,59,62),(167,132,125),(212,72,133),(66,137,181),
          (195,81,131),(55,142,195)]
checks=0
def check(kind,frame,img,where):
    global checks
    def probe(x,y,rgba):
        global checks
        got = img.getpixel((x,y))
        assert max(abs(a-b) for a,b in zip(got,rgba))<=3, (where,kind,frame,x,y,got,rgba)
        checks+=1
    if kind=='modes':
        for i,color in enumerate(opaque):
            if i==3 and where!='browser':continue # librsvg 2.54 lacks plus-lighter
            for y,target in [(10,tuple((a+b)/2 for a,b in zip((54,141,194),color))),
                             (30,color),(50,opaque[0])]:
                if i==3 and y==10: target=(152,182,255)
                probe(i*20+10,y,(*target,255))
        return
    if kind=='child':
        probe(20,20,(255,0,0,255))
        probe(80,20,(0,0,255,255))
        return
    for x in range(160):
        mask=1
        opacity=0.5
        left = (x<112)
        right = (x>=48)
        if kind=='stencil':
            dx=round(frame*8/12)
            left = dx<=x<112+dx
            right = 48+dx<=x
            mask = (8+dx<=x<144+dx) * (0.5 if 64<=x<88 else 1)
            opacity=0.25+frame/24
        a=1 if left else 0
        b=0.5 if kind=='nested' and right else int(right)
        if kind=='pass':
            a*=opacity; b*=opacity; opacity=1
        alpha = b+a*(1-b)
        scale = mask*opacity
        # libRSVG path is premultiplied; screenshots are straight RGB.
        if where=='browser' and alpha*scale>0: scale=1/alpha
        probe(x,20,(round(a*(1-b)*scale*255),0,round(b*scale*255),round(mask*opacity*alpha*255)))

for kind,indices in frames.items():
    html=root/(kind+'.html')
    _,svg,data=render.extract(html)
    w,h=data['w'],data['h']
    for f,px in render.frames(html,svg,w,h,1,indices):
        still=(root/f'{kind}-{f}.svg').read_text().replace('<defs>','<g id="cam"/><defs>',1)
        render.setup(still,w,h)
        _,offline=render.frame(json.dumps([f,{}]))
        for label,raw in [('node',px),('svg',offline)]:
            image=Image.frombytes('RGBA',(w,h),raw,'raw','BGRA')
            check(kind,f,image,label)
        assert px==offline, (kind,f)
print('PASS',checks,'probes: nested opacity, child multiply, animated masking, 16 blend modes and visible legacy difference in independent Node/librsvg + SVG paths')
if os.getenv('GROUP_BROWSER'):
    from playwright.sync_api import sync_playwright
    checks=0
    with sync_playwright() as pw:
        browser=pw.chromium.launch(executable_path=os.environ['GROUP_BROWSER'],headless=True,
            args=['--disable-gpu','--disable-dev-shm-usage'])
        page=browser.new_page(offline=True)
        errors=[]
        page.on('pageerror',lambda e: errors.append(str(e)))
        for kind,indices in frames.items():
            html=root/(kind+'.html')
            _,_,data=render.extract(html)
            page.set_viewport_size(dict(width=data['w'],height=data['h']))
            page.goto(html.as_uri())
            page.add_style_tag(content='html,body{background:transparent!important}button{display:none!important}')
            for f in indices:
                page.evaluate('f => window.Animuse.render(f)',f)
                image=Image.open(io.BytesIO(page.screenshot(omit_background=True))).convert('RGBA')
                image.save(root/f'{kind}-{f}-browser.png')
                check(kind,f,image,'browser')
        assert not errors,errors
        print('PASS',browser.version,checks,'offline Chromium RGBA probes including all 17 masked group blend modes')
        browser.close()

html=root/'Beacon.html'
_,svg,data=render.extract(html)
w,h=data['w'],data['h']
fingerprints=set()
for f,px in render.frames(html,svg,w,h,1,[0,12,24,36,48,60,72,84]):
    fingerprints.add(hash(px))
    if f in (0,24,48,72):
        Image.frombytes('RGBA',(w,h),px,'raw','BGRA').save(root/f'Beacon-{f}.png')
assert len(fingerprints)==8
print('PASS Beacon 8 distinct samples in four seconds, 4 stills exported')
