"""Independent 3×3 canvas-axis hard dilation after eye/pupil projection."""
from pathlib import Path
import io
import base64
import zlib
import json
import math
import subprocess
import sys
import zipfile

import numpy as np
from PIL import Image

models,stereo,output=(Path(p).resolve() for p in sys.argv[1:4])
mono=Path(sys.argv[4]).resolve() if len(sys.argv)==5 else None
output.mkdir(parents=True,exist_ok=True)
w,h,gutter=128,112,4
sy,sx=slice(gutter,gutter+h),slice(gutter,gutter+w)
projectRect=(slice(gutter,-gutter),slice(gutter,-gutter))


def iris():
    a=math.radians(27)
    r=np.array([[math.cos(a),-math.sin(a)],[math.sin(a),math.cos(a)]])@np.diag([math.sqrt(1.65),1/math.sqrt(1.65)])
    hexes=[np.exp(1j*i*2*math.pi/3) for i in range(3)]
    for u,v in zip(hexes,hexes[1:]+hexes[:1]):
        for i in range(3):
            for j in range(3-i):
                for corner in range(1,3 if i+j < 2 else 2):
                    p=((3*i+corner)*u+(3*j+corner)*v)/9
                    yield r@[p.real,p.imag]


taps=list(iris())


def temporal(name,frame):
    if name=="outside": return [(0,np.ones(h))]
    q=(np.arange(4)+.5)/4
    phase=np.where(q<.5,np.sqrt(q/2),1-np.sqrt((1-q)/2))
    t=frame+.125-.5+phase
    lo,hi=(2,4-1e-12) if frame>=2 else (0,2-1e-12)
    def cut(x): return np.clip(x,lo,hi)
    if name=="parallel": return zip(cut(t),np.ones((4,h))/4)
    # Four windows, up-readout -0.625 frames; shared temporal nodes,
    # independent row interpolation. Clamp the real shot before solving.
    extra=.625/4
    nodes=np.unique(cut(np.r_[t,t[0]-extra,t[0]-2*extra,t[-1]+extra,t[-1]+2*extra]))
    offsets=-.625*((np.arange(h)+.5)/h-.5)
    weights=np.array([np.interp(cut(t[:,None]+offsets),nodes,np.eye(len(nodes))[i]).mean(axis=0)
                      for i in range(len(nodes))])
    assert np.max(abs(weights.sum(axis=0)-1)) < 1e-10
    return zip(nodes,weights)


def canvas_box(bounds,z,t,tap,eye,motion,name):
    if name=="outside":
        mm,fstop,sensor,baseline=18,22,70,0
    else:
        mm,fstop,sensor,baseline=200,1.3+6.7*min(1,t/2),16,.19
    disparity=w*math.sqrt(3)/2*eye*baseline*(1/7-1/z)
    radius=w*mm**2/(2*fstop*sensor*(5000-mm))*(1-5/z)
    dx,dy=np.asarray(tap)*radius+np.array([motion+disparity,0])
    def coverage(n,a,b):
        p=np.arange(-gutter,n+gutter)
        return np.maximum(0,np.minimum(b,p+1)-np.maximum(a,p))
    l,u,r,d=bounds
    return np.outer(coverage(h,u+dy,d+dy),coverage(w,l+dx,r+dx))


def grow(p):
    padded=np.pad(p,1)
    return np.maximum.reduce([padded[i:i+p.shape[0],j:j+p.shape[1]]
                              for i in range(3) for j in range(3)])


def crop_early(p):
    a=np.zeros_like(p)
    a[projectRect]=p[projectRect]
    return a


def sample(name,f,eye,mode=None):
    total=np.zeros((h,w))
    for t,weight in temporal(name,f):
        for k in taps:
            a=canvas_box((-19.8,24.3,-1.15 if name=="outside" else -2.1,97.8),2.5,t,k,eye,9*t,name)
            if name!="outside":
                a += canvas_box((26.2,17.3,76.1,86.7),2.5,t,k,eye,9*t,name)
            b=canvas_box((-18,26.5,52.3,99.8),8,t,k,eye,-4*(f if name=="pinhole" else t),name)
            r=canvas_box((-32,4.6,107.3,105.8),14,t,k,eye,0,name)
            if mode=="no halo": a,b=crop_early(a),crop_early(b)
            inner=a if mode=="skip inner" else grow(a)
            cut=.8*.7*inner*b
            if mode=="no halo": cut=crop_early(cut)
            if mode=="invert first" and name=="pinhole":
                m=grow(1-cut)
            else:
                g=cut if mode=="skip outer" else grow(cut)
                m=1-g if name=="pinhole" else g
            opacity=.8 if name=="pinhole" else .9
            total+=(r*m)[sy,sx]*weight[:,None]*(opacity*.85/len(taps))
    return total*255


def archive(name,count,source=None):
    dest=output/(name+("-agent" if source else "")+".zip")
    result=subprocess.run([str(stereo),str((source or models)/(name+".animuse")),str(dest),"--transparent"],
                          check=True,capture_output=True,text=True)
    assert json.loads(result.stdout)["images"]==count*2
    with zipfile.ZipFile(dest) as z:
        assert z.testzip() is None
        return {(i,eye):np.asarray(Image.open(io.BytesIO(z.read(f"{n}/frame_{i:08d}.tiff"))).convert("RGBA"),dtype=np.int16)
                for i in range(count) for eye,n in [(-1,"left"),(1,"right")]}


def compound(name,frame,eye,revision=None):
    """Six separate projected bands, not samples of the application's graph."""
    sums=np.zeros((5,h,w))
    for t,weight in temporal(name,frame):
        for k in taps:
            a=canvas_box((-19.8,24.3,-2.1,97.8),2.5,t,k,eye,9*t,name)
            a+=canvas_box((26.2,17.3,76.1,86.7),2.5,t,k,eye,9*t,name)
            b=canvas_box((-18,26.5,52.3,99.8),8,t,k,eye,-4*(frame if name=="pinhole" else t),name)
            r=canvas_box((-32,4.6,107.3,105.8),14,t,k,eye,0,name)
            c,d,e,f,g,j=[canvas_box((lo,21.25,hi,88.75),z,t,k,eye,0,name)
                         for z,lo,hi in [(4,14.25,34.75),(6,93.25,98.75),(7,7.25,17.75),
                                         (9,73.25,79.75),(11,48.25,56.75),(13,83.25,87.75)]]
            def add(dst,src): return dst+(1-dst)*src
            base=.8*(1-grow(.7*b*.8*grow(a)))
            paper=1-.9*grow(c)
            leaf=.5*.8*a
            fold=1-.8*grow(j)
            def second(page1): return add(add(page1,.7*e)*(1-f),.5*g)
            first=add(base*paper,leaf)*(1-d)
            no_grow=add(base*(1-.9*c),leaf)*(1-d)
            swapped=add(base,leaf)*paper*(1-d)
            before_fold=second(first)
            reference=before_fold*fold
            if revision=="strength":
                revised=before_fold*(1-.24*grow(j))
            elif revision=="order":
                # Independently write the changed stack expression with F
                # before the additive nested source, not after the E union.
                after_window=base*paper*(1-f)
                first=add(after_window,leaf)*(1-d)
                revised=add(add(first,.7*e),.5*g)*fold
            else:
                revised=reference
            for i,m in enumerate([revised,reference if revision else second(no_grow)*fold,
                                   before_fold*(1-.8*j),first,second(swapped)*fold]):
                sums[i]+=(r*m)[sy,sx]*weight[:,None]*(.85/len(taps))
    return sums*255


def check_compound(chat=None):
    worst=0
    neg=np.zeros(4)
    samples=0
    for name in ["parallel","pinhole"]:
        data=archive("stack-"+name,4)
        if chat and name=="pinhole":
            agent=archive("stack-"+name,4,source=chat)
            assert all(np.array_equal(data[key],agent[key]) for key in data),"Agent's saved edit changed rendered artwork"
        for (frame,eye),p in data.items():
            ref=compound(name,frame,eye)
            err=float(np.max(abs(p[:,:,3]-ref[0])))
            assert err<4,(name,frame,eye,err)
            worst=max(worst,err)
            neg=np.maximum(neg,np.max(abs(p[:,:,3]-ref[1:]),axis=(1,2)))
            samples+=p[:,:,3].size
    assert np.all(neg>10),neg
    print(f"PASS {samples} compound TIFF alpha samples, peak {worst:.3f}/255; " +
          ", ".join(f"{k} {v:.1f}/255" for k,v in zip(["paper not grown","fold not grown","no page two","wrong order"],neg))+
          ("; reopened Agent stack byte-identical RGBA." if chat else "."))


def routed(name,frame,eye):
    """A source sibling subtracts inside beta, before beta's own halo."""
    sums=np.zeros((5,h,w))
    for t,weight in temporal(name,frame):
        for k in taps:
            a=canvas_box((-19.8,24.3,-2.1,97.8),2.5,t,k,eye,9*t,name)
            a+=canvas_box((26.2,17.3,76.1,86.7),2.5,t,k,eye,9*t,name)
            b=canvas_box((-18,26.5,52.3,99.8),8,t,k,eye,-4*(frame if name=="pinhole" else t),name)
            r=canvas_box((-32,4.6,107.3,105.8),14,t,k,eye,0,name)
            ink=canvas_box((31.3,29.25,38.7,84.75),6.5,t,k,eye,0,name)
            wrong_plane=canvas_box((31.3,29.25,38.7,84.75),8,t,k,eye,0,name)
            extra=1.5/(.65 if name=="pinhole" else 1)
            painted=canvas_box((31.3-extra,29.25-extra,38.7+extra,84.75+extra),6.5,t,k,eye,0,name)
            beta=.7*b*.8*grow(a)
            for i,alpha in enumerate([grow(beta*(1-.82*grow(ink))),
                                      grow(beta*(1-.82*ink)),
                                      grow(beta*(1-.82*grow(wrong_plane))),
                                      grow(beta*(1-.82*grow(painted))),
                                      grow(beta)*(1-.82*grow(ink))]):
                m,opacity=(1-alpha,.8) if name=="pinhole" else (alpha,.9)
                sums[i]+=(r*m)[sy,sx]*weight[:,None]*(.85*opacity/len(taps))
    return sums*255


def check_routed(chat=None):
    peak=0
    negative=np.zeros(4)
    n=0
    for name in ("parallel","pinhole"):
        frames=archive("routed-"+name,4)
        if chat and name=="pinhole":
            reread=archive("routed-"+name,4,source=chat)
            assert all(np.array_equal(frames[key],reread[key]) for key in frames)
        for (frame,eye),rgba in frames.items():
            actual=rgba[:,:,3]
            ref=routed(name,frame,eye)
            err=float(np.max(abs(actual-ref[0])))
            assert err<4,(name,frame,eye,err)
            peak=max(peak,err)
            negative=np.maximum(negative,np.max(abs(actual-ref[1:]),axis=(1,2)))
            n+=actual.size
    assert np.all(negative>6),negative
    print(f"PASS {n} routed sibling TIFF alpha samples, peak {peak:.3f}/255; " +
          ", ".join(f"{k} {v:.1f}/255" for k,v in zip(["skip grow","parent plane","stroke included","wrong mask stage"],negative)) +
          ("; saved Agent/direct native RGBA exact." if chat else "."))


def check_plates(chat=None,verify_decode=False):
    plate=Image.open(io.BytesIO(base64.b64decode(json.loads((models/"plate.animuse").read_text())["assets"][0]["pngBase64"])))
    opposite=Image.open(io.BytesIO(base64.b64decode(json.loads((models/"plate-rgb-swapped.animuse").read_text())["assets"][0]["pngBase64"])))
    assert plate.mode==opposite.mode=="RGBA" and plate.size==(48,40)
    rgba=np.array(plate,dtype=float)/255
    other=np.array(opposite,dtype=float)/255
    assert np.array_equal(rgba[:,:,3],other[:,:,3]) and np.any(rgba[:,:,:3]!=other[:,:,:3])
    dark=rgba[:,:,3]*(.2126*rgba[:,:,0]+.7152*rgba[:,:,1]+.0722*rgba[:,:,2])
    def pixels(tex,z,t,tap,eye):
        # Texel-center interpolation; zero outside the actual source,
        # never an SVG or the renderer's own coverage as the oracle.
        radius=w*200**2/(2*(1.3+6.7*min(1,t/2))*16*(5000-200))*(1-5/z)
        tx,ty=np.array(tap)*radius+np.array([w*math.sqrt(3)/2*eye*.19*(1/7-1/z),0])
        x=np.arange(-gutter,w+gutter)-19-tx
        y=np.arange(-gutter,h+gutter)-28-ty
        ix=np.floor(x).astype(int); iy=np.floor(y).astype(int)
        fx=x-ix; fy=y-iy
        def sample(ox,oy):
            vx,vy=ix+ox,iy+oy
            clip=(0<=vy[:,None])&(vy[:,None]<40)&(0<=vx)&(vx<48)
            return tex[np.ix_(np.clip(vy,0,39),np.clip(vx,0,47))]*clip
        return ((1-fy[:,None])*(sample(0,0)*(1-fx)+sample(1,0)*fx)
                +fy[:,None]*(sample(0,1)*(1-fx)+sample(1,1)*fx))
    a=archive("plate",4)
    b=archive("plate-rgb-swapped",4)
    assert all(np.array_equal(a[k],b[k]) for k in a), "opposite colour changed an alpha-only matte"
    if chat:
        c=archive("plate",4,source=chat)
        assert all(np.array_equal(a[k],c[k]) for k in a),"reopened Agent project decoded differently"
    peak=0
    neg=np.zeros(3)
    count=0
    for (frame,eye),img in a.items():
        ideal=np.zeros((4,h,w))
        for t,weight in temporal("parallel",frame):
            for k in taps:
                l=canvas_box((-19.8,24.3,-2.1,97.8),2.5,t,k,eye,9*t,"parallel")
                l+=canvas_box((26.2,17.3,76.1,86.7),2.5,t,k,eye,9*t,"parallel")
                m=canvas_box((-18,26.5,52.3,99.8),8,t,k,eye,-4*t,"parallel")
                r=canvas_box((-32,4.6,107.3,105.8),14,t,k,eye,0,"parallel")
                base=r*.9*grow(.7*.8*m*grow(l))
                raw=pixels(rgba[:,:,3],6.7,t,k,eye)
                for i,mask in enumerate([grow(raw),raw,grow(pixels(dark,6.7,t,k,eye)),grow(pixels(rgba[:,:,3],8,t,k,eye))]):
                    ideal[i]+=(base*(1-.75*.83*mask))[sy,sx]*weight[:,None]*(.85/len(taps))
        errors=np.max(abs(img[:,:,3]-ideal*255),axis=(1,2))
        assert errors[0]<5,(frame,eye,errors)
        peak=max(peak,errors[0]); neg=np.maximum(neg,errors[1:])
        visible=img[:,:,3]>5
        assert np.all(img[visible,0]>=252) and np.max(img[:,:,1:3])==0
        count+=img[:,:,3].size
    assert np.all(neg>6),neg
    if verify_decode:
        corrupt=json.loads((models/"plate.animuse").read_text())
        payload=base64.b64decode(corrupt["assets"][0]["pngBase64"])
        offset=payload.index(b"IDAT")
        size=int.from_bytes(payload[offset-4:offset],"big")
        forged=b"\0"*size
        wrong=b"IDAT"+forged
        corrupt["assets"][0]["pngBase64"]=base64.b64encode(
            payload[:offset]+wrong+zlib.crc32(wrong).to_bytes(4,"big")+payload[offset+size+8:]).decode()
        bad=output/"corrupt-valid-crc.animuse"
        bad.write_text(json.dumps(corrupt))
        dest=output/"forbidden.zip"
        result=subprocess.run([str(stereo),str(bad),str(dest),"--transparent"],capture_output=True,text=True)
        assert result.returncode!=0 and "蒙版源的 PNG 素材缺失或无效" in result.stderr and not dest.exists(),result.stderr
    print(f"PASS {count} independent PNG-alpha samples, max {peak:.3f}/255; " +
          ", ".join(f"{k} {v:.1f}/255" for k,v in zip(["sharp","luminance","wrong source depth"],neg)) +
          "; inverted RGB encodes byte-identical RGBA."+
          (" Agent reopen matches." if chat else "")+(" Corrupt PNG fails closed." if verify_decode else ""))


def check_revisions(chat=None):
    base=archive("mask-original",4)
    latest={kind:archive("mask-"+kind,4) for kind in ("strength","order")}
    original_reference={key:compound("pinhole",*key)[0] for key in base}
    for key,rgba in base.items():
        assert np.max(abs(rgba[:,:,3]-original_reference[key]))<4
    peak=0; samples=0
    for kind,frames in latest.items():
        if chat:
            author=archive("mask-"+kind,4,source=chat)
            assert all(np.array_equal(author[k],frames[k]) for k in frames),"Agent project changed regenerated pixels"
        change=0; shifted=0; intact=0; wrong=0
        for key,rgba in frames.items():
            truth=compound("pinhole",*key,revision=kind)[0]
            err=np.max(abs(rgba[:,:,3]-truth))
            assert err<4, (kind,key,err)
            peak=max(peak,err)
            a,b=base[key][:,:,3],rgba[:,:,3]
            change=max(change,np.max(abs(b-a)))
            wrong=max(wrong,np.max(abs(b-original_reference[key])))
            shifted+=np.count_nonzero(abs(b-a)>10)
            intact+=np.count_nonzero(a==b)
            samples+=a.size
        assert change>20 and wrong>19 and shifted>=32 and intact>samples/4,(kind,change,shifted,intact)
        print(f"PASS {kind}: {shifted} changed alpha samples >10/255; largest change {change}/255; {intact} original positions unchanged.")
    print(f"PASS {samples} edited optical alpha samples, max {peak:.3f}/255; original readback also matches." +
          (" Both reopened Agent projects yield byte-identical RGBA." if chat else ""))


def check_registration(chat=None):
    doc=json.loads((models/"register-base.animuse").read_text())
    png=base64.b64decode(doc["assets"][0]["pngBase64"])
    plate=Image.open(io.BytesIO(png))
    assert plate.mode=="RGBA" and plate.size==(48,40)
    ink=np.asarray(plate,dtype=float)[:,:,3]/255
    x,y=np.meshgrid(np.arange(-gutter,w+gutter)+.5,np.arange(-gutter,h+gutter)+.5)

    def inverse_basis(angle,mirror,mirrorY,mirror_last=False):
        # Preserve exact cardinal symmetries; derive general orthogonal
        # inverses separately from the Swift renderer and its matrices.
        c,s={0:(1,0),90:(0,1),180:(-1,0),270:(0,-1)}.get(
            angle,(math.cos(math.radians(angle)),math.sin(math.radians(angle))))
        sx,sy=(-1 if mirror else 1),(-1 if mirrorY else 1)
        return (sx*c,sy*s,-sx*s,sy*c) if mirror_last else (sx*c,sx*s,-sy*s,sy*c)

    def sample(t,tap,eye,basis,pivot,motion):
        z=6.7
        radius=w*200**2/(2*(1.3+6.7*min(1,t/2))*16*(5000-200))*(1-5/z)
        ox,oy=np.array(tap)*radius+np.array([w*math.sqrt(3)/2*eye*.19*(1/7-1/z),0])
        if motion: ox,oy=ox+2*t,oy-t
        a,b,c,d=basis
        u,v=x-ox-pivot[0],y-oy-pivot[1]
        u,v=a*u+b*v,c*u+d*v
        u+=pivot[0]-19.5
        v+=pivot[1]-28.5
        ix,iy=np.floor(u).astype(int),np.floor(v).astype(int)
        fx,fy=u-ix,v-iy
        def texel(dx,dy):
            px,py=ix+dx,iy+dy
            legal=(0<=px)&(px<48)&(0<=py)&(py<40)
            return np.where(legal,ink[np.clip(py,0,39),np.clip(px,0,47)],0)
        return ((1-fx)*((1-fy)*texel(0,0)+fy*texel(0,1))+
                fx*((1-fy)*texel(1,0)+fy*texel(1,1)))

    variants=[("base",0,False,False),("three-quarter",270,False,False),
              ("mirror",0,True,False),("mirror-three-quarter",270,True,False),
              ("vertical",0,False,True),("vertical-three-quarter",270,False,True),
              ("both",0,True,True),("both-three-quarter",270,True,True),
              ("quarter",90,False,False),("half",180,False,False),
              ("mirror-quarter",90,True,False),("mirror-half",180,True,False),
              ("vertical-quarter",90,False,True),("vertical-half",180,False,True),
              ("both-quarter",90,True,True),("both-half",180,True,True),
              ("diagonal",45,False,False),("oblique",37,True,False),
              ("fine",359,False,True),("both-oblique",131,True,True)]
    states,clips,signatures={},{},{}
    for key,angle,mirror,mirrorY in variants:
        name="register-"+key
        data=archive(name,4)
        if chat and key!="base":
            result=archive(name,4,source=chat)
            assert all(np.array_equal(data[k],result[k]) for k in data),(key,"separate Agent render differs")
        clips[key]=data
        pivot=(43,48)
        normal=inverse_basis(angle,mirror,mirrorY)
        states[key]=((normal,pivot,True),
            (inverse_basis(angle,mirror,mirrorY,mirror_last=True),pivot,True),
            (normal,(0,0),True),(normal,pivot,False),
            (inverse_basis(0,False,False),pivot,True),
            (inverse_basis(angle,False,mirrorY),pivot,True),
            (inverse_basis(angle,mirror,False),pivot,True))
        # Four angles × four authored reflection settings produce eight
        # repeated bases, plus four distinct oblique ones. Equivalent authored
        # forms must render the same entire clip, not merely a chosen patch.
        shape=tuple(rgba[:,:,3].tobytes() for rgba in data.values())
        if normal in signatures:
            assert shape==signatures[normal],(key,"physically equivalent source basis changed alpha")
        else:
            signatures[normal]=shape
    assert len(signatures)==12 and len(set(signatures.values()))==12

    # Cache reference fields by exact mathematical basis rather than by the
    # authored command. All twenty physical TIFF reads are still compared.
    references={state for alternatives in states.values() for state in alternatives}
    n=0; peak=0; counter=np.zeros(6)
    for frame,eye in clips["base"]:
        ref={state:np.zeros((h,w)) for state in references}
        for t,weight in temporal("parallel",frame):
            for k in taps:
                a=canvas_box((-19.8,24.3,-2.1,97.8),2.5,t,k,eye,9*t,"parallel")
                a+=canvas_box((26.2,17.3,76.1,86.7),2.5,t,k,eye,9*t,"parallel")
                b=canvas_box((-18,26.5,52.3,99.8),8,t,k,eye,-4*t,"parallel")
                r=canvas_box((-32,4.6,107.3,105.8),14,t,k,eye,0,"parallel")
                receiver=r*.9*grow(.7*.8*b*grow(a))
                for (basis,pivot,motion),expected in ref.items():
                    alpha=sample(t,k,eye,basis,pivot,motion)
                    expected+=(receiver*(1-.75*.83*grow(alpha)))[sy,sx]*weight[:,None]*(.85/len(taps))
        for key,alternatives in states.items():
            actual=clips[key][frame,eye][:,:,3]
            d=np.asarray([np.max(abs(actual-ref[state]*255)) for state in alternatives])
            assert d[0]<5,(key,frame,eye,d)
            counter=np.maximum(counter,d[1:])
            peak=max(peak,d[0]); n+=actual.size
    assert np.all(counter>8),counter

    where=png.index(b"IDAT"); size=int.from_bytes(png[where-4:where],"big")
    altered=b"IDAT"+bytes(size)
    bad=png[:where]+altered+zlib.crc32(altered).to_bytes(4,"big")+png[where+size+8:]
    for name in ("register-mirror-quarter","register-both-half","register-oblique"):
        corrupt=json.loads((models/(name+".animuse")).read_text())
        corrupt["assets"][0]["pngBase64"]=base64.b64encode(bad).decode()
        source=output/(name+"-invalid.animuse")
        source.write_text(json.dumps(corrupt))
        dest=output/(name+"-forbidden.zip")
        denied=subprocess.run([str(stereo),str(source),str(dest),"--transparent"],capture_output=True,text=True)
        assert denied.returncode!=0 and "蒙版源的 PNG 素材缺失或无效" in denied.stderr and not dest.exists()
    print(f"PASS {n} fixed registration/mirror PNG alpha samples, max {peak:.3f}/255; "+
          ", ".join(f"{kind} {err:.1f}/255" for kind,err in zip(
              ["mirror after rotation","wrong pivot","frozen XY","no orientation","missing local X","missing local Y"],counter))+
          "; malformed 90°/180°/37° PNGs refused." +
          (" All nineteen reopened Agent projects match native TIFF RGBA exactly." if chat else ""))



def check_plate_offsets(chat=None):
    cases=[("offset-flat",0,False,False,(.5,-.75)),
           ("offset-mirror",90,True,False,(-1.25,.75)),
           ("offset-both",270,True,True,(.75,1.25)),
           ("offset-oblique",37,True,False,(-.75,1.5))]
    png=base64.b64decode(json.loads((models/"register-offset-flat-base.animuse").read_text())["assets"][0]["pngBase64"])
    plate=Image.open(io.BytesIO(png))
    assert plate.mode=="RGBA" and plate.size==(48,40)
    ink=np.asarray(plate,dtype=float)[:,:,3]/255
    x,y=np.meshgrid(np.arange(-gutter,w+gutter)+.5,np.arange(-gutter,h+gutter)+.5)
    def sample(t,k,eye,m,delta):
        z=6.7
        radius=w*200**2/(2*(1.3+6.7*min(1,t/2))*16*(5000-200))*(1-5/z)
        ox,oy=np.array(k)*radius+np.array([w*math.sqrt(3)/2*eye*.19*(1/7-1/z),0])
        # Independent stage-axis registration, applied before the inverse
        # authored orthogonal basis; original keyframes continue moving the plate.
        u=x-ox-2*t-delta[0]-43
        v=y-oy+t-delta[1]-48
        a,b,c,d=m
        u,v=a*u+b*v+43-19.5,c*u+d*v+48-28.5
        ix,iy=np.floor(u).astype(int),np.floor(v).astype(int)
        fx,fy=u-ix,v-iy
        def texel(dx,dy):
            px,py=ix+dx,iy+dy
            return np.where((0<=px)&(px<48)&(0<=py)&(py<40),ink[np.clip(py,0,39),np.clip(px,0,47)],0)
        return (1-fx)*((1-fy)*texel(0,0)+fy*texel(0,1))+fx*((1-fy)*texel(1,0)+fy*texel(1,1))

    count=0; peak=0; negative=np.zeros(3); changes=[]
    for key,degrees,mirror,mirrorY,delta in cases:
        a,b={0:(1,0),90:(0,1),270:(0,-1)}.get(
            degrees,(math.cos(math.radians(degrees)),math.sin(math.radians(degrees))))
        sign_x,sign_y=(-1 if mirror else 1),(-1 if mirrorY else 1)
        matrix=(sign_x*a,sign_x*b,-sign_y*b,sign_y*a)
        stages=[delta,(0,0),tuple(round(c) for c in delta),
                (matrix[0]*delta[0]+matrix[2]*delta[1],matrix[1]*delta[0]+matrix[3]*delta[1])]
        name="register-"+key
        original=archive(name+"-base",4)
        moved=archive(name,4)
        if chat:
            agent=archive(name,4,source=chat)
            assert all(np.array_equal(moved[k],agent[k]) for k in moved),key
        changed=0
        for (frame,eye),rgba in moved.items():
            ref=np.zeros((4,h,w))
            for t,weight in temporal("parallel",frame):
                for k in taps:
                    a=canvas_box((-19.8,24.3,-2.1,97.8),2.5,t,k,eye,9*t,"parallel")
                    a+=canvas_box((26.2,17.3,76.1,86.7),2.5,t,k,eye,9*t,"parallel")
                    b=canvas_box((-18,26.5,52.3,99.8),8,t,k,eye,-4*t,"parallel")
                    r=canvas_box((-32,4.6,107.3,105.8),14,t,k,eye,0,"parallel")
                    receiver=r*.9*grow(.7*.8*b*grow(a))
                    for j,shift in enumerate(stages):
                        alpha=sample(t,k,eye,matrix,shift)
                        ref[j]+=(receiver*(1-.75*.83*grow(alpha)))[sy,sx]*weight[:,None]*(.85/len(taps))
            after,before=rgba[:,:,3],original[frame,eye][:,:,3]
            error=np.max(abs(after-ref*255),axis=(1,2))
            original_error=np.max(abs(before-ref[1]*255))
            assert error[0]<5 and original_error<5,(key,frame,eye,error,original_error)
            changed+=np.count_nonzero(abs(after-before)>=3)
            peak=max(peak,error[0],original_error); count+=after.size+before.size
            negative=np.maximum(negative,error[1:])
        assert changed>24,(key,changed)
        changes.append(changed)
    assert np.all(negative>4),negative

    where=png.index(b"IDAT"); size=int.from_bytes(png[where-4:where],"big")
    altered=b"IDAT"+bytes(size)
    bad=png[:where]+altered+zlib.crc32(altered).to_bytes(4,"big")+png[where+size+8:]
    corrupt=json.loads((models/"register-offset-mirror.animuse").read_text())
    corrupt["assets"][0]["pngBase64"]=base64.b64encode(bad).decode()
    source=output/"offset-invalid.animuse"
    source.write_text(json.dumps(corrupt))
    dest=output/"offset-forbidden.zip"
    denied=subprocess.run([str(stereo),str(source),str(dest),"--transparent"],capture_output=True,text=True)
    assert denied.returncode!=0 and "蒙版源的 PNG 素材缺失或无效" in denied.stderr and not dest.exists()
    print(f"PASS {count} original and offset optical alpha samples, max {peak:.3f}/255; "
          f"ignored shift {negative[0]:.1f}/255, whole-pixel rounding {negative[1]:.1f}/255, "
          f"rotating shift with source axes {negative[2]:.1f}/255; changed >=3: {changes}; damaged plate refused."
          +(" All four reopened Agent projects match native TIFF RGBA exactly." if chat else ""))


def verify_movie(compound_stack=False):
    manifest=models/("stack-movie.json" if compound_stack else "grow-movie.json")
    source="stack-pinhole.animuse" if compound_stack else "pinhole.animuse"
    manifest.write_text(json.dumps({"version":1,"jobs":[{"source":source,"format":"mp4","audio":False}]}))
    movie=output/"video"
    assert not movie.exists() or not any(movie.iterdir()),"use a fresh movie output folder"
    subprocess.run([str(mono),"--output",str(movie),"--manifest",str(manifest)],check=True,capture_output=True)
    file=next(movie.glob("*.mp4"))
    info=json.loads(subprocess.check_output(["ffprobe","-v","error","-count_frames","-show_streams","-of","json",str(file)]))["streams"]
    assert info[0]["codec_name"]=="h264"
    assert info[0]["avg_frame_rate"]=="24/1" and info[0]["nb_read_frames"]=="4"
    raw=subprocess.check_output(["ffmpeg","-v","error","-i",str(file),"-an","-f","rawvideo","-pix_fmt","rgb24","-"])
    rgb=np.frombuffer(raw,dtype=np.uint8).reshape(4,h,w,3).astype(np.int16)
    alpha=np.stack([compound("pinhole",n,0)[0] if compound_stack else sample("pinhole",n,0) for n in range(4)],axis=0)
    target=np.stack([alpha*0+255,255-alpha,255-alpha],axis=-1)
    diff=abs(rgb-target)
    max_mean,max_p99=(5,35) if compound_stack else (3,16)
    assert diff.mean()<max_mean and np.quantile(diff,.99)<max_p99 and len({p.tobytes() for p in rgb})==4
    print(f"PASS exported H.264 MP4, 4 distinct frames at 24 fps, RGB mean {diff.mean():.3f}/255 and p99 {np.quantile(diff,.99):.1f}/255.")


if len(sys.argv)==6 and sys.argv[4]=="--compound-movie":
    mono=Path(sys.argv[5]).resolve()
    verify_movie(compound_stack=True)
    sys.exit(0)


if len(sys.argv)>4 and sys.argv[4]=="--offset":
    check_plate_offsets(Path(sys.argv[5]).resolve() if len(sys.argv)>5 else None)
    sys.exit(0)


if len(sys.argv)>4 and sys.argv[4]=="--registration":
    check_registration(Path(sys.argv[5]).resolve() if len(sys.argv)>5 else None)
    sys.exit(0)


if len(sys.argv)>4 and sys.argv[4]=="--revisions":
    check_revisions(Path(sys.argv[5]).resolve() if len(sys.argv)>5 else None)
    sys.exit(0)


if len(sys.argv)>4 and sys.argv[4] in ("--plates","--plates-verify"):
    check_plates(Path(sys.argv[5]).resolve() if len(sys.argv)>5 else None, sys.argv[4]=="--plates-verify")
    sys.exit(0)


if len(sys.argv)>4 and sys.argv[4]=="--routed":
    check_routed(Path(sys.argv[5]).resolve() if len(sys.argv)>5 else None)
    sys.exit(0)


if len(sys.argv)>4 and sys.argv[4]=="--compound":
    check_compound(Path(sys.argv[5]).resolve() if len(sys.argv)>5 else None)
    sys.exit(0)


peak=samples=0
negative={k:0. for k in ["no halo","skip inner","skip outer","invert first"]}
for name in ("parallel","pinhole","outside"):
    count=3 if name=="outside" else 4
    for (f,eye),p in archive(name,count).items():
        real=p[:,:,3]
        ideal=sample(name,f,eye)
        err=float(np.max(abs(real-ideal)))
        peak=max(peak,err)
        assert err<4,(name,f,eye,err)
        if name=="outside":
            assert real[55,0]>70 and real[55,2]==0
        assert np.max(p[:,:,1:3])==0 and np.min(p[real>5,0])>=252
        for key in negative:
            negative[key]=max(negative[key],float(np.max(abs(real-sample(name,f,eye,key)))))
        samples += real.size
assert all(v>10 for v in negative.values()),negative
bad=output/"reference-half-scale-must-refuse.zip"
denied=subprocess.run([str(stereo),str(models/"pinhole.animuse"),str(bad),"--scale","0.5"],
                      capture_output=True,text=True)
assert denied.returncode!=0 and "1×" in denied.stderr and not bad.exists()
print(f"PASS {samples} projected growth TIFF alpha samples, peak {peak:.3f}/255; " +
      ", ".join(f"{k} {v:.1f}/255" for k,v in negative.items()) +
      "; fractional reference raster refused before publication. Not Metal.")

if mono:
    verify_movie()
