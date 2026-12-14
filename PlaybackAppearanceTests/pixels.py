from pathlib import Path
import sys
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'Examples'/'Cinema'))
import render
root=Path(sys.argv[1]);w,h=320,180
def output(name,indices):
    page=root/(name+'.html')
    _,svg,_=render.extract(page)
    return dict(render.frames(page,svg,w,h,1,indices))
def rgb(buf,x,y):
    i=(y*w+x)*4
    b,g,r,a=buf[i:i+4]
    return r,g,b,a
a=output('Spring-Cycle',[18,24,30,36,48])
v=(140,85,223,255)
assert [rgb(a[t],x,90) for t,x in [(18,140),(24,220),(30,140),(36,60),(48,220)]]==[v]*5
b=output('Reverse-Hold',[12,24,60])
assert rgb(b[12],180,90)==rgb(b[24],60,90)==rgb(b[60],60,90)==v
assert a==output('Trace-Colors',[18,24,30,36,48]),'guide leaked into ordinary render'
p=output('Symmetry-Pairs',[0,24])
assert p[0]!=p[24]
def center(buf,color):
    pts=[(i//4%w,i//4//w) for i in range(0,len(buf),4) if buf[i:i+4]==bytes(color)]
    return tuple(sum(a[k] for a in pts)/len(pts) for k in range(2))
assert abs(center(p[0],(161,174,52,255))[1]-center(p[24],(161,174,52,255))[1])>6
print('PASS independent rendered camera frames: ping-pong, reverse hold, unchanged viewing-only guides, and reflected skinned art')
