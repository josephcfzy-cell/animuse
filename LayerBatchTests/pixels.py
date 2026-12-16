"""Render the actual exported SVG and independently inspect hierarchy and hole pixels."""
from pathlib import Path
import sys
sys.path.insert(0, str(Path(__file__).resolve().parents[1]/'Examples'/'Cinema'))
import render
root=Path(sys.argv[1])
def get(name,w,h,indices):
    html=root/(name+'.html')
    _,svg,_=render.extract(html)
    decoded=dict(render.frames(html,svg,w,h,1,indices))
    def pixel(f,x,y):
        i=4*(y*w+x)
        b,g,r,a=decoded[f][i:i+4]
        return (r,g,b,a)
    return pixel
g=get('Layer-Batch',640,360,[0,24])
mint=(130,230,207,255); violet=(172,146,230,255)
assert g(0,140,100)==mint and g(24,160,136)==mint and g(0,160,136)[3]==0
assert g(0,480,210)==violet and g(24,480,210)==violet
p=get('Vector-Bucket',200,160,[0])
assert p(0,65,70)==(255,150,46,255)
assert p(0,128,87)[3]==0 and p(0,12,12)[3]==0
assert p(0,24,70)==(124,222,245,255)
print("PASS raster hierarchy, unchanged witness, desired interior, preserved hole and original outline.")
f=get('Stack-Before',180,120,[0,24])
q=get('Stack-After',180,120,[0,24])
assert f(0,83,54)==(235,65,103,255) and f(24,83,54)==(235,65,103,255)
assert q(0,83,54)==(37,220,160,255) and q(24,83,54)==(37,220,160,255)
assert all(f(i,142,80)==q(i,142,80)==(129,118,223,255) for i in [0,24])
print("PASS shape-order pixels: unchanged animated geometry, only overlap order flipped.")

# Validate exported artwork, not a second copy of the fill algorithm. The
# production timeline must still agree with the checked-in SVG runtime.
yellow=(251,170,50,255); ink=(65,98,138,255); red=(227,71,95,255)
cube=get('Bucket-Cubic',240,160,[0])
assert cube(0,52,70)==yellow and cube(0,75,70)[3]==0 and cube(0,70,70)==ink
holes=get('Bucket-Holes',240,160,[0])
assert holes(0,37,67)==yellow and holes(0,122,80)==yellow
assert all(holes(0,x,y)[3]==0 for x,y in ((80,80),(60,80),(164,78),(5,5)))
assert holes(0,80,52)==ink
visible=get('Bucket-Visible',240,160,[24])
changed=get('Bucket-Recolor',240,160,[24])
for sample,value in ((visible,yellow),(changed,red)):
    for x,y in ((45,75),(195,75),(86,103),(115,103),(24,85),(201,24),(204,135)):
        assert sample(24,x,y)==value, (x,y,sample(24,x,y))
    for x,y in ((20,65),(220,65),(180,20),(197,140)):
        assert sample(24,x,y)==ink, (x,y,sample(24,x,y))
    assert sample(24,160,80)[3]==0 and sample(24,11,12)[3]==0
raster=get('Bucket-Frame',240,160,[0])
assert raster(0,32,32)==yellow and raster(0,120,80)[3]==0 and raster(0,5,5)[3]==0
alpha=get('Bucket-Swatch',240,160,[0,24])
for f,y in ((0,70),(24,80)):
    for x in (40,120):
        color=alpha(f,x,y)
        assert color[3]==128 and all(abs(color[i]-red[i]/2)<=1 for i in range(3)), color
tail=get('Bucket-Tail',240,160,[0])
cut=get('Bucket-Cut',240,160,[0])
assert tail(0,9,80)[3]==0 and tail(0,32,80)==ink and tail(0,132,80)==ink
assert cut(0,9,80)==ink and cut(0,132,80)[3]==0 and cut(0,210,80)==ink
weld=get('Bucket-Weld',240,160,[0])
assert weld(0,103,60)==ink and weld(0,53,60)==ink
print('PASS exported pixels: exact split cubic, nested holes, 12 px seam without gutters, hidden-layer exclusion, alpha-preserving swatches, BGRA trace, welded tail and selective interval cut.')
lamp=get('L06-Marquee',640,360,[0,12,24,36])
for idx in [0,24,36]:
    assert lamp(idx,486,88)==(235,227,177,255)
    assert lamp(idx,510,330)==(42,56,76,255)
assert lamp(0,120,120)==(255,177,62,255) and lamp(0,240,120)==(73,167,245,255)
for idx in [24,36]:
    assert lamp(idx,168,152)==(255,177,62,255)
    assert lamp(idx,168,302)==(73,167,245,255)
    assert lamp(idx,240,120)[3]==0 and lamp(idx,120,120)[3]==0
assert lamp(12,144,136)==(255,177,62,255)
print("PASS L06 OUTPUT: decoded actual HTML/SVG from reopened pack, F0/F12/F24/F36: pivot and companion colors at transformed centers, vacated areas clear, moon + hills unchanged.")

# Regression D15: use the real JS timeline AND the separately exported
# stand-alone SVGs. Neither evaluator knows anything about source roles.
import json
from xml.etree import ElementTree as ET
before=get('Linked-Before',240,160,[0])
after=get('Linked-After',240,160,[0])
assert before(0,74,70)[3]==0 and after(0,74,70)==yellow
assert before(0,70,70)==after(0,79,70)==ink
blue=(23,105,205,255)
movie=get('Linked-Fill',240,160,list(range(25)))
centers=[]
probed=0
for f in range(25):
    tree=ET.parse(root/f'Linked-{f}.svg').getroot()
    if not any(el.get('id')=='cam' for el in tree.iter()):
        ET.SubElement(tree,'{http://www.w3.org/2000/svg}g',{'id':'cam'})
    render.setup(ET.tostring(tree),240,160)
    _,bgra=render.frame(json.dumps([f,{}]))
    def still(x,y):
        i=4*(240*y+x)
        b,g,r,a=bgra[i:i+4]
        return (r,g,b,a)
    for x,y,color in [(40,70,yellow),(89,70,blue),(2,70,(0,0,0,0)),(60,70,yellow)]:
        assert still(x,y)==movie(f,x,y)==color,(f,x,y,still(x,y),movie(f,x,y))
    def center(p):
        row=[x+0.5 for x in range(64,86) if p(x,70)==ink]
        assert len(row) in (3,4),(f,row)
        return sum(row)/len(row)
    live=center(lambda x,y:movie(f,x,y))
    baked=center(still)
    assert abs(live-baked)<=0.5,(f,live,baked)
    centers.append(baked)
    # The source is a circle of radius 42 with a 4-pixel outline. Skip
    # antialiasing bands, compare *both* exports to the analytic interior,
    # and verify the outside is clear, not just that two renderers agree.
    for y in range(160):
        for x in range(240):
            if abs(x+0.5-baked)<4:
                continue
            r2=(x+0.5-60)**2+(y+0.5-70)**2
            if r2<38**2:
                expected=yellow if x+0.5<baked else blue
            elif r2>46**2:
                expected=(0,0,0,0)
            else:
                continue
            assert still(x,y)==movie(f,x,y)==expected,(f,x,y,expected,still(x,y),movie(f,x,y))
            probed+=1
assert all(a<=b for a,b in zip(centers,centers[1:])) and centers[0]==70 and centers[-1]==79,centers
assert movie(0,74,70)==blue and movie(24,74,70)==yellow
print(f"PASS D15: {probed:,} pixel pairs from 25 timeline frames and 25 baked SVGs; divider moved 70→79, witness pixel changed blue→amber.")

# A genuinely bowed boundary, animated by changing only its two Bézier
# handles. y(t) = 2 + 150*t by construction, so this independent oracle
# needs neither the Swift clipping kernel nor a fitted/observed center.
curved=get('Linked-Curve',240,160,list(range(25)))
tested=0
for f in range(25):
    tree=ET.parse(root/f'Linked-Curve-{f}.svg').getroot()
    if not any(el.get('id')=='cam' for el in tree.iter()):
        ET.SubElement(tree,'{http://www.w3.org/2000/svg}g',{'id':'cam'})
    render.setup(ET.tostring(tree),240,160)
    _,buf=render.frame(json.dumps([f,{}]))
    for y in range(24,136):
        t=(y+0.5-2)/150
        boundary=88+3*t*(1-t)*(68-112*f/24)
        for x in range(24,176):
            if abs(x+0.5-boundary)<7:
                continue
            expected=yellow if x+0.5<boundary else blue
            i=4*(240*y+x)
            b,g,r,a=buf[i:i+4]
            assert (r,g,b,a)==curved(f,x,y)==expected,(f,x,y,boundary,(r,g,b,a),curved(f,x,y),expected)
            tested+=1
    for x,y in [(2,77),(200,77),(30,1),(28,155)]:
        i=4*(240*y+x)
        assert buf[i+3]==curved(f,x,y)[3]==0
assert curved(0,120,77)==yellow and curved(24,120,77)==blue
print(f"PASS D15 curved divider: {tested:,} analytic pixel pairs from 25 HTML frames and 25 independent SVGs; at y=77 the cubic moves 139→55 while the chord stays at x=88.")
