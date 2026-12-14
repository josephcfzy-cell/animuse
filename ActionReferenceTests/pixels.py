"""Check reviewed action edits in actual HTMExport output, not UI or provider mocks.
Run against ANIMUSE_PERFORMANCE_EVIDENCE/Actions after StudioChatTests/run.sh.
"""
from pathlib import Path
import sys, math, json
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'Examples'/'Cinema'))
import render
from PIL import Image

root = Path(sys.argv[1])
frames = {}
for revision,(name,ids) in enumerate([
    ('save',['save_action','link_action','apply_action']),
    ('edit',['source_key','source_key','source_track','instance_action']),
    ('fork',['instance_action','retarget_action','link_action'])
],1):
    receipt = json.loads((root/(name+'.receipt.json')).read_text())
    assert receipt['tools']==ids and receipt['revision']==revision, (name,receipt)
    assert receipt['state']=='committed_in_document' and not receipt['providerVerified']
    html = root/(name+'.html')
    _,svg,_ = render.extract(html)
    for frame,raw in render.frames(html,svg,480,300,1,[12,60,84,108]):
        frames[name,frame]=Image.frombytes('RGBA',(480,300),raw,'raw','BGRA')

def tip(image, right):
    points = [(x+0.5,y+0.5) for x in (range(225,480) if right else range(0,225)) for y in range(60,260)
              if image.getpixel((x,y))==(253,236,185,255)]
    assert len(points)>150,('lost marker',right,len(points))
    return tuple(sum(p[k] for p in points)/len(points) for k in (0,1))

# Predicted positions from authored angles and source/destination arm lengths,
# independent of exported matrices. The saved and copied poses are identical.
for name in ('save','edit','fork'):
    for count in (12,60,84,108):
        image = frames[name,count]
        left = tip(image,False)
        right = tip(image,True)
        if count in (12,60,108):
            angle = 30 if count == 60 and name != 'save' else 20
            assert abs(left[1]-(96+60*math.sin(math.radians(angle))))<0.5,(name,count,left,angle)
        right_angle = 40 if name=='fork' and count==84 else 0
        assert abs(right[1]-(96+120*math.sin(math.radians(right_angle))))<0.5,(name,count,right,right_angle)
    assert frames[name,12].tobytes()==frames[name,108].tobytes(),name
    print(name,'left@60',tip(frames[name,60],False),'right@84',tip(frames[name,84],True))
assert frames['save',60].tobytes()!=frames['edit',60].tobytes()
assert frames['edit',60].tobytes()==frames['fork',60].tobytes()
sheet = Image.new('RGBA',(480*3,300*3))
for y,n in enumerate(('save','edit','fork')):
    for x,frame in enumerate((60,84,108)): sheet.paste(frames[n,frame],(480*x,300*y))
sheet.save(root/'action-plates.png')
print('PASS 12 frames · 3 committed action states; retarget moves the 120 px arm; copied pixels unchanged.')
