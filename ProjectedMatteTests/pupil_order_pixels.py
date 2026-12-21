"""Independent painter ordering across correlated finite aperture rays in real TIFF/video."""
from pathlib import Path
import io
import json
import math
import subprocess
import sys
import zipfile

import numpy as np
from PIL import Image

fixtures, stereo, out = (Path(p).resolve() for p in sys.argv[1:4])
mono = Path(sys.argv[4]).resolve() if len(sys.argv)==5 else None
out.mkdir(parents=True, exist_ok=True)
w,h = 128,112
strength = .8*.7*.9*.85
units = 20/(w*math.sqrt(3))


def triangle():
    rotation = math.radians(27)
    rot = np.array([[math.cos(rotation),-math.sin(rotation)],
                    [math.sin(rotation),math.cos(rotation)]]) @ np.diag([1.65**.5,1.65**-.5])
    a = np.arange(3) * 2*math.pi/3
    corners = np.c_[np.cos(a),np.sin(a)]
    points=[]
    for p,q in zip(corners,np.roll(corners,-1,axis=0)):
        for i in range(3):
            for j in range(3-i):
                points.append(rot @ (((3*i+1)*p+(3*j+1)*q)/9))
                if i+j < 2:
                    points.append(rot @ (((3*i+2)*p+(3*j+2)*q)/9))
    assert len(points)==27
    return points


taps=triangle()


def times(n,rolling):
    # Movie time in source frames. 4 inverse-CDF triangular quantiles,
    # phase +.125 and half-span .5; keep each scheduled sample in its shot.
    quantiles=np.array([.25,math.sqrt(.1875),1-math.sqrt(.1875),.75])
    stamps=n+.125-.5+quantiles
    lo,hi=(2,4-1e-11) if n>=2 else (0,2-1e-11)
    if not rolling:
        return [(np.clip(t,lo,hi),np.ones(h)/4) for t in stamps]
    readout=-.625
    extra=abs(readout)/4
    knots=np.unique(np.clip(np.r_[stamps,stamps[0]-extra,stamps[0]-2*extra,
                                 stamps[-1]+extra,stamps[-1]+2*extra],lo,hi))
    byrow=np.zeros((len(knots),h))
    rows=((np.arange(h)+.5)/h-.5)*readout
    for stamp in stamps:
        coordinates=np.clip(stamp+rows,lo,hi)
        for i in range(len(knots)):
            e=np.zeros(len(knots))
            e[i]=1
            byrow[i] += np.interp(coordinates,knots,e)/4
    assert np.max(abs(byrow.sum(axis=0)-1)) < 1e-10
    return zip(knots,byrow)


def box(bounds,tap,t,eye,z,x):
    # Neutral parallel and neutral pinhole aim at the same calibrated chart.
    fstop=1.3+6.7*min(1,t/2)
    power=w*200**2/(2*fstop*16*(5000-200))
    stereo=w*math.sqrt(3)*.5*eye*.19*(1/7-1/z)
    dx,dy=np.asarray(tap)*(power*(1-5/z))+np.array([stereo+x,0])
    l,u,r,b=np.asarray(bounds)+np.array([dx,dy,dx,dy])
    def coverage(start,end,length):
        q=np.arange(length)
        return np.maximum(0,np.minimum(end,q+1)-np.maximum(start,q))
    return np.outer(coverage(u,b,h),coverage(l,r,w))


def order(n,eye,rolling,mode="sampled"):
    cov=np.zeros((h,w))
    red=np.zeros((h,w))
    for t,row_weights in times(n,rolling):
        for tap in taps:
            a=box((12,14,78,90),tap,t,eye,2.5,9*t)
            b=box((46,36,118,108),tap,t,eye,8,-4*(n if rolling else t))
            pixel=a*b*row_weights[:,None]*strength/len(taps)
            cov+=pixel
            # Euclidean origin distance in metres from the virtual pupil
            # eye; compare squared distance to avoid sharing implementation.
            aperture=1.3+6.7*min(1,t/2)
            power=w*200**2/(2*aperture*16*(5000-200))
            if mode=="wrong eye":
                ex= -eye*.19
            else:
                ex=eye*.19
            ey=0
            if mode not in ("frozen time", "frozen pupil"):
                ex+=tap[0]*power*5*units/10
                ey=tap[1]*power*5*units/10
            rankTime=n if mode=="frozen time" else t
            l=(-math.sqrt(26)+1.2*rankTime*units-ex)**2+ey**2+8**2
            r=(3-ex)**2+ey**2+9**2
            if l<r or mode=="Z only":
                red+=pixel
    fractions=np.divide(red,cov,out=np.zeros_like(red),where=cov>0)
    def enc(v):
        return np.where(v<=.0031308,v*12.92,1.055*np.clip(v,0,1)**(1/2.4)-.055)
    rgb=np.stack([enc(fractions)*cov,np.zeros_like(cov),enc(1-fractions)*cov],axis=-1)
    return cov*255,rgb*255


def readTIFF(name):
    dest=out/(name+".zip")
    rendered=subprocess.run([str(stereo),str(fixtures/(name+".animuse")),str(dest),"--transparent"],
                            check=True,capture_output=True,text=True)
    assert json.loads(rendered.stdout)["images"] == 8
    with zipfile.ZipFile(dest) as z:
        assert z.testzip() is None
        return {(n,eye):np.asarray(Image.open(io.BytesIO(z.read(f"{label}/frame_{n:08d}.tiff"))).convert("RGBA"),dtype=np.int16)
                for n in range(4) for eye,label in [(-1,"left"),(1,"right")]}


samples=0
worstAlpha=worstPaint=0.
negative={k:0. for k in ["wrong eye","frozen time","frozen pupil","Z only"]}
cache={}
for kind in ("parallel","pinhole"):
    for scope in ("group","global"):
        key=kind+"-"+scope
        data=readTIFF(key)
        cache[key]=data
        for (n,s),pix in data.items():
            a,rgb=order(n,s,kind=="pinhole")
            premul=pix[:,:,:3]*(pix[:,:,3:4]/255.0)
            err=float(np.max(abs(pix[:,:,3]-a)))
            e=float(np.max(abs(premul-rgb)))
            assert err<4 and e<4.5,(key,n,s,err,e)
            worstAlpha=max(worstAlpha,err); worstPaint=max(worstPaint,e); samples+=a.size
            for k in negative:
                bad=order(n,s,kind=="pinhole",k)[1]
                negative[k]=max(negative[k],float(np.max(abs(premul-bad))))
        if scope=="global":
            for key2,pix in data.items():
                assert np.array_equal(pix,cache[kind+"-group"][key2]),(kind,key2)
assert all(x > 12 for x in negative.values()),negative
print(f"PASS {samples} ordered TIFF alpha and {samples*3} RGB samples, max {worstAlpha:.3f}/255 alpha and {worstPaint:.3f}/255 premultiplied RGB; negatives " +
      ", ".join(f"{k}={v:.1f}/255" for k,v in negative.items()) + ". No Metal.")

if mono:
    # Prove the actual movie encoder receives the same synthetic plate,
    # not a previously rendered image. Transparency mattes to white in MP4.
    src=fixtures/'pinhole-group.animuse'
    manifest=fixtures/'pupil-order-movie.json'
    manifest.write_text(json.dumps({"version":1,"jobs":[{"source":src.name,"format":"mp4","audio":False}]}))
    destination=out/'movie'
    subprocess.run([str(mono),"--output",str(destination),"--manifest",str(manifest)],check=True,capture_output=True)
    video=next(destination.glob("*.mp4"))
    streams=json.loads(subprocess.check_output(["ffprobe","-v","error","-count_frames","-show_streams","-of","json",str(video)]))["streams"]
    assert len(streams)==1 and streams[0]["avg_frame_rate"]=="24/1" and streams[0]["nb_read_frames"]=="4"
    raw=subprocess.check_output(["ffmpeg","-v","error","-i",str(video),"-an","-f","rawvideo","-pix_fmt","rgb24","-"])
    actual=np.frombuffer(raw,dtype=np.uint8).reshape(4,h,w,3).astype(np.int16)
    expected=[]
    for n in range(4):
        alpha,rgb=order(n,0,True)
        expected.append(rgb+255-alpha[:,:,None])
    diff=abs(actual-np.stack(expected))
    assert diff.mean()<3 and np.quantile(diff,.99)<16 and len({p.tobytes() for p in actual})==4
    print(f"PASS actual H.264 MP4, 4 distinct frames at 24 fps, mean {diff.mean():.3f}/255, p99 {np.quantile(diff,.99):.1f}/255 RGB.")


def verify_oblique():
    pupil_points=triangle()
    # A rolled, oblique camera checks that the pupil moves in camera right/down,
    # not in world screen axes.
    doc=json.loads((fixtures/'pinhole-group.animuse').read_bytes())
    yaw,pitch,roll=8.,-5.,17.
    lens=doc['camera']['multiplane']['camera3D']
    for name,v in [('yaw',yaw),('pitch',pitch),('roll',roll)]:
     lens[name]['defaultValue']=v
    inp=out/'oblique.animuse'; inp.write_text(json.dumps(doc))
    destination=out/'oblique.zip'
    subprocess.run([str(stereo),str(inp),str(destination),'--transparent','--range','1:2'],check=True,capture_output=True)

    # Independent optical basis constructed using a gaze vector and cross
    # products; then measure true eye-to-world-origin distance at every sample.
    a,b,r=np.radians([yaw,pitch,roll])
    fwd=np.array([math.sin(a)*math.cos(b),math.sin(b),math.cos(a)*math.cos(b)])
    right=np.cross([0,1,0],fwd);right/=np.linalg.norm(right)
    down=np.cross(fwd,right)
    u=np.cos(r)*right+np.sin(r)*down
    v=np.cos(r)*down-np.sin(r)*right
    focal=w/2*math.sqrt(3)
    focus=5/fwd[2]
    sub=4
    scale=np.arange(sub)[None,:]/sub+.5/sub
    colon=np.arange(w)[:,None]+scale-w/2
    rows=np.arange(h)[:,None]+scale-h/2
    x,y=np.meshgrid(colon.ravel(),rows.ravel())
    strength=.8*.7*.9*.85
    peakA=peakRGB=neg=0.
    verified=0
    for n in (1,2):
     for side,label in [(-1,'left'),(1,'right')]:
      coverage=np.zeros((h,w)); red=np.zeros((h,w)); unrolled=np.zeros((h,w))
      m=side*.19
      for t,weight in times(n,True):
       p=w*200**2/(2*(1.3+6.7*min(1,t/2))*16*(focus*1000-200))
       for xTap,yTap in pupil_points:
        bend=p*focus/focal
        eye=u*(m+xTap*bend)+v*yTap*bend
        wrong=u*m+np.array([xTap,yTap,0])*bend
        az=(x-m*focal/7-p*xTap)/focal
        el=(y-p*yTap)/focal
        dirs=[fwd[i]+u[i]*az+v[i]*el for i in range(3)]

        def stamp(box,z,shift):
         l,a,r,b=box
         scale=z/10*units
         step=(z-eye[2])/dirs[2]
         sx=(eye[0]+dirs[0]*step)/scale-shift
         sy=(eye[1]+dirs[1]*step)/scale
         covered=(sx>=l-w/2)&(sx<=r-w/2)&(sy>=a-h/2)&(sy<=b-h/2)
         return covered.reshape(h,sub,w,sub).mean(axis=(1,3))

        cov=stamp((12,14,78,90),2.5,9*t)*stamp((46,36,118,108),8,-4*n)*weight[:,None]*strength/27
        near=np.array([-math.sqrt(26.)+1.2*t*units,0,8.])
        far=np.array([3.,0,9.])
        if np.linalg.norm(near-eye)<np.linalg.norm(far-eye):
         red+=cov
        if np.linalg.norm(near-wrong)<np.linalg.norm(far-wrong):
         unrolled+=cov
        coverage+=cov

      def color(amount):
       q=np.divide(amount,coverage,out=np.zeros_like(coverage),where=coverage>0)
       def srgb(c):return np.where(c<.0031308,12.92*c,1.055*c**(1/2.4)-.055)
       return np.stack([srgb(q)*coverage,q*0,srgb(1-q)*coverage],axis=-1)*255
      with zipfile.ZipFile(destination) as z:
       d=np.asarray(Image.open(io.BytesIO(z.read(f'{label}/frame_{n:08d}.tiff'))).convert('RGBA'),dtype=np.int16)
      actual=d[:,:,:3]*d[:,:,3:4]/255
      eA=float(abs(d[:,:,3]-255*coverage).max()); eRGB=float(abs(actual-color(red)).max())
      peakA=max(peakA,eA);peakRGB=max(peakRGB,eRGB)
      neg=max(neg,float(abs(actual-color(unrolled)).max()))
      verified+=h*w
      assert eA<5 and eRGB<6,(n,side,eA,eRGB)
    assert neg>12,neg
    print(f"PASS {verified} tilted-camera alpha pixels and {verified*3} RGB; actual peaks {peakA:.3f}, {peakRGB:.3f}/255, unrolled-pupil negative {neg:.1f}/255.")


verify_oblique()
