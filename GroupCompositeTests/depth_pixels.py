"""Analytic overlap and Z tests for Animuse host output, not a Metal capture."""
from pathlib import Path
import sys, os, json, io
from PIL import Image, ImageChops
sys.path.insert(0, str(Path(__file__).resolve().parents[1]/'Examples'/'Cinema'))
import render
root = Path(sys.argv[1]).resolve()
checks = 0

def expected(kind,frame,x):
    if 16 <= x < 44:
        return (255,255,0,255)
    if kind=='depth-exempt' and x>=112:
        return (0,128,128,255)
    if not (24 + frame <= x < 136 + frame):
        return (0,255,0,255)
    if kind == 'depth-blend':
        return (0,128,0,255)
    if x < 112:
        return (128,128,0,255)
    if kind in ('depth-nested','depth-optical'):
        return (0,191,64,255)
    return (0,128,128,255)

def test(image,kind,frame,route,scale=1):
    global checks
    for x in range(0,160):
        if min(abs(x-edge+0.5) for edge in [0,16,44,24+frame,112,136+frame,160])<=1.5:
            continue
        want = expected(kind,frame,x)
        for y in (12,48,84):
            got = image.getpixel((int((x+.5)*scale),int((y+.5)*scale)))
            assert max(abs(a-b) for a,b in zip(got,want))<=4,(route,kind,frame,x,y,got,want)
            checks+=1

def focus(image,frame,route):
    global checks
    # At 0 the near red edge is sharp at x=112; at 12 its defocus
    # spills onto the blue member but gets cut by the group matte.
    l,r=[image.getpixel((x,48)) for x in (109,114)]
    if frame==0:
        assert l[0] >= 120 and r[0] < 5,(route,l,r)
    if frame==12:
        assert 55<l[0]<115 and 10<r[0]<70,(route,l,r)
        assert image.getpixel((151,48))==(0,255,0,255),(route,'matte leaked')
    checks+=1

def tilted(image,data,f):
    """Independent ray/rectangle solution. No DOM/canvas readback code reused."""
    global checks
    ranges={0:(0,160,12),1:(48,160,20),3:(0,112,5),4:(16,44,8),5:(24+f,136+f,6)}
    h={i:data['pinhole'][i]['h'][f*10:f*10+10] for i in ranges}
    def probe(x,y):
        hit={}
        for i,(lo,hi,z) in ranges.items():
            m=h[i]
            a,b,p=m[0]-x*m[2],m[3]-x*m[5],x*m[8]-m[6]
            c,d,q=m[1]-y*m[2],m[4]-y*m[5],y*m[8]-m[7]
            u,v=(p*d-b*q)/(a*d-b*c),(a*q-c*p)/(a*d-b*c)
            xx,yy=80+(u-80)*10/z,48+(v-48)*10/z
            hit[i]=lo<=xx<hi and 0<=yy<96
        if hit[4]:return (255,255,0,255)
        if hit[5] and hit[3]:
            return (128,128,0,255) if hit[0] else (255,0,0,128)
        if hit[5] and hit[1]:
            return (0,191,64,255) if hit[0] else (0,0,255,64)
        return (0,255,0,255) if hit[0] else (0,0,0,0)
    for x in range(1,159,3):
        for y in range(1,95,3):
            want=probe(x+.5,y+.5)
            if any(probe(x+.5+i,y+.5+j)!=want for i in (-2,2) for j in (-2,2)):
                continue
            got=image.getpixel((x,y))
            assert max(abs(a-b) for a,b in zip(got,want))<=6,('tilted',f,x,y,got,want)
            checks+=1

plans=['depth','depth-exempt','depth-nested','depth-blend','depth-focus']
for kind in plans:
    html=root/(kind+'.html')
    _,svg,data=render.extract(html)
    for f,px in render.frames(html,svg,160,96,1,[0,6,12]):
        still=(root/f'{kind}-{f}.svg').read_text().replace('<defs>','<g id="cam"/><defs>',1)
        render.setup(still,160,96)
        _,offline=render.frame(json.dumps([f,{}]))
        for route,raw in [('runtime',px),('standalone',offline)]:
            frame=Image.frombytes('RGBA',(160,96),raw,'raw','BGRA')
            if kind=='depth-focus':
                focus(frame,f,route)
            else:
                test(frame,kind,f,route)
        if kind!='depth-focus':
            assert px==offline,(kind,f)
print('PASS',checks,'cross-Z offline samples, three edit times, static SVG vs actual JS player, rack and masked blur.')
if os.environ.get('GROUP_BROWSER'):
    from playwright.sync_api import sync_playwright
    checks=0
    with sync_playwright() as pw:
        browser=pw.chromium.launch(executable_path=os.environ['GROUP_BROWSER'],headless=True,
            args=['--disable-gpu','--disable-dev-shm-usage'])
        page=browser.new_page(offline=True)
        errors=[]
        page.on('pageerror',lambda e: errors.append(str(e)))
        for kind in plans+['depth-optical','depth-tilted','Tidal-Beacon']:
            html=root/(kind+'.html')
            _,_,data=render.extract(html)
            for scale in ([1,2] if kind=='depth-optical' else [1]):
                page.set_viewport_size(dict(width=data['w']*scale,height=data['h']*scale))
                page.goto(html.as_uri())
                page.add_style_tag(content='html,body{background:transparent!important}button{display:none!important}')
                unique=set()
                for f in ([0,12,24,36,48,60,72,84,0] if kind=='Tidal-Beacon' else [0,6,12,0]):
                    # Resize and projective CSS layers commit asynchronously.
                    # Wait for a paint, not a timer, before assessing pixels.
                    page.evaluate('''async f => {
                      window.Animuse.render(f);
                      await new Promise(r => requestAnimationFrame(() => requestAnimationFrame(r)));
                    }''',f)
                    raw=page.screenshot(omit_background=True)
                    frame=Image.open(io.BytesIO(raw)).convert('RGBA')
                    if not unique:
                        first=frame
                    elif f==0:
                        diff=ImageChops.difference(first,frame)
                        # Chromium can round a filter pass to an adjacent
                        # eight-bit value after compositing-layer promotion.
                        assert max(top for _,top in diff.getextrema())<=2,(kind,'scrub',diff.getextrema())
                        continue
                    unique.add(frame.tobytes())
                    frame.save(root/f'{kind}-{f}-browser.png')
                    if kind=='depth-focus':
                        focus(frame,f,'browser')
                    elif kind=='depth-tilted':
                        tilted(frame,data,f)
                    elif kind!='Tidal-Beacon':
                        test(frame,kind,f,'browser',scale)
                if kind in ('Tidal-Beacon','depth-tilted'):
                    assert len(unique)==(8 if kind=='Tidal-Beacon' else 3)
        assert not errors,errors
        print('PASS',browser.version,checks,'offline Chromium samples: nested cross-plane groups, moving matte, foreground occlusion, focus and pinhole camera at 1x and 2x scale.')
        browser.close()
