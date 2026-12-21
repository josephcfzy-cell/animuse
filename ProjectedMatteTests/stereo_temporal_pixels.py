"""Independent optical/time reference for real stereo TIFF and MOV delivery.

Usage: stereo_temporal_pixels.py FIXTURES ANIMUSE_STEREO OUTPUT [AGENT_PACKS]
Generate fixtures with ANIMUSE_STEREO_TEMPORAL_EVIDENCE=FIXTURES bash ProjectedMatteTests/run.sh.
"""
from functools import lru_cache
import io
import json
import math
from pathlib import Path
import subprocess
import sys
import zipfile

import numpy as np
from PIL import Image

SCENES, CLI, OUT = [Path(s).resolve() for s in sys.argv[1:4]]
AGENT = Path(sys.argv[4]).resolve() if len(sys.argv) > 4 else None
OUT.mkdir(parents=True, exist_ok=True)
W, H, FOCAL, CUT = 192, 128, 96 * 3**.5, 7.
ALPHA = .75 * .7 * .8 * .8 * .9
COLORS = np.array([[192,64,18],[22,76,205],[240,160,32]]) / 255.
PROFILES = {
    "agent-target": (360,12,-.375,0,"triangle",True),
    "no-exterior": (360,12,-.375,0,"triangle",True),
    "no-cuts": (360,12,-.375,0,"triangle",True),
    "sharp": (360,12,-.375,0,"triangle",True),
    "scan": (360,12,.5,.75,"sine",True),
    "scan-up": (360,12,.5,-.75,"sine",True),
    "instant": (0,1,0,0,"box",False),
    "grain": (0,1,0,0,"box",False),
}


def linear(c):
    return np.where(c <= .04045,c/12.92,((c+.055)/1.055)**2.4)


def srgb(c):
    return np.where(c <= .0031308,12.92*c,1.055*np.maximum(c,0)**(1/2.4)-.055)


def curve(t, values):
    return np.interp(t,[0,6],values[:2]) if t < CUT else np.interp(t,[CUT,14],values[2:])


def integrate_lobes(x,low,high,sigma):
    if sigma < .25:
        return np.maximum(0,np.minimum(x+.5,high)-np.maximum(x-.5,low))
    t = math.sqrt(2)*sigma
    return np.array([.5*(math.erf((high-i)/t)-math.erf((low-i)/t)) for i in x])


@lru_cache(maxsize=56)
def ray(optics, offset, t, local, variant, width, height):
    # Authored local displacements on each sheet are inverse-projected from
    # these screen rectangles. Only local source x/opacity can hold at center.
    local_t = local if local is not None else t
    pan = curve(t,[96,91.5,104,100])-W/2
    zoom = curve(t,[1,1.08,.96,1.05])
    focus = curve(t,[7.5,10.5,5.5,11])
    yaw = math.radians(-6 if optics=="oblique" else 0)
    ca, sa = math.cos(yaw), math.sin(yaw)
    z_eye = -offset*sa
    scale = min(width/W,height/H)
    sigma = (0 if variant=="sharp" else min(64,min(36,24*abs(10/(16-z_eye)-10/(focus-z_eye)))*zoom*scale))
    x, y = np.arange(width)+.5,np.arange(height)+.5

    def rectangle(z,l,top,r,bottom,d):
        if not yaw:
            shift = FOCAL * offset * (1/9 - 1/z)
            eye_pan = pan * (10/z if optics=="pinhole" else 1)
            screen_x = lambda a: width/2+(a-W/2+d+shift-eye_pan)*zoom*scale
            screen_y = lambda a: height/2+(a-H/2)*zoom*scale
            return np.outer(integrate_lobes(y,screen_y(top),screen_y(bottom),sigma),
                            integrate_lobes(x,screen_x(l),screen_x(r),sigma))
        # For a tilted camera the image of the depth rectangle is a
        # trapezoid. Integrate the Gaussian over its moving cross section.
        def edge(u):
            distance_x = ((u-W/2+d)*z-10*pan)/FOCAL
            depth = ca*z+sa*distance_x
            px = width/2+(FOCAL*((ca*distance_x-sa*z-offset)/depth+offset/9))*zoom*scale
            return px, height/2+(top-H/2)*z/depth*zoom*scale,height/2+(bottom-H/2)*z/depth*zoom*scale
        a,b = edge(l),edge(r)
        steps = math.ceil(12*(b[0]-a[0]))
        step = (b[0]-a[0])/steps
        fraction = (np.arange(steps)+.5)/steps
        cols,lows,highs = (i+(j-i)*fraction for i,j in zip(a,b))
        if sigma < .25:
            value = np.zeros((height,width))
            for cx,lo,hi in zip(cols,lows,highs):
                value[:,min(width-1,max(0,int(cx)))] += integrate_lobes(y,lo,hi,0)*step*(0<=cx<width)
            return value
        gy = np.column_stack([integrate_lobes(y,lo,hi,sigma) for lo,hi in zip(lows,highs)])
        gx = np.exp(-.5*((cols[:,None]-x[None,:])/sigma)**2)
        return (gy@gx)*(step/(sigma*math.sqrt(2*math.pi)))

    near = (0 if variant=="no-exterior" else
            curve(local_t,[.8,.61,.74,.88])*rectangle(6,-20,25,-3,101,curve(local_t,[0,36,-14,12])))
    far = .8*rectangle(19,60,31,81,85,curve(t,[0,66,-12,15]))
    a = (ALPHA*(near+far))[:,:,None]
    c = COLORS[0 if t < 4.25 else 1 if t < CUT else 2]
    return np.concatenate((a*linear(c),a),axis=2)


def temporal(optics, offset, frame, variant, width=W, height=H, *, ideal_scan=False):
    angle,n,phase,scan,profile,hold = PROFILES[variant]
    if angle:
        q = (np.arange(n)+.5)/n
        if profile=="triangle": q = np.where(q<.5,np.sqrt(q/2),1-np.sqrt((1-q)/2))
        if profile=="sine": q = np.arccos(1-2*q)/math.pi
        times = frame+phase+(q-.5)*angle/360
    else: times = np.array([frame])
    lo = CUT if variant!="no-cuts" and frame>=CUT else 0
    hi = np.nextafter(CUT if variant!="no-cuts" and frame<CUT else 24.,0)
    clamp = lambda v: np.clip(v,lo,hi)
    paint = lambda t: ray(optics,offset,float(t),frame if hold else None,variant,width,height)
    if not scan: result = np.mean([paint(t) for t in clamp(times)],axis=0)
    else:
        count = math.ceil(n/2)
        extra = np.arange(1,count+1)*abs(scan)/(2*count)
        basis = np.unique(clamp(np.r_[times[0]-extra,times,times[-1]+extra]))
        raster = np.array([paint(t) for t in basis])
        result = np.zeros_like(raster[0])
        for row in range(height):
            time_grid = clamp(times+((row+.5)/height-.5)*scan)
            for t in time_grid:
                if ideal_scan:
                    result[row] += paint(t)[row]/n
                    continue
                b = min(len(basis)-1,np.searchsorted(basis,t))
                a = max(0,b-1)
                m = 0 if basis[b]==basis[a] else (t-basis[a])/(basis[b]-basis[a])
                result[row] += ((1-m)*raster[a,row]+m*raster[b,row])/n
    a = result[:,:,3:]
    c = np.divide(result[:,:,:3],a,where=a>0,out=np.zeros_like(result[:,:,:3]))
    return 255*np.concatenate((srgb(c)*a,a),axis=2)


def fitted(optics, offset, frame, standard):
    pal = standard.startswith("pal")
    ratio, h = (16/15,576) if pal else (8/9,480)
    scale = min((768 if pal else 640)/W,h/H)
    iw,ih = round(W*scale),round(H*scale)
    raw = temporal(optics,offset,frame,"agent-target",iw,ih)
    enc = np.zeros((h,720,4))
    q = (np.arange(720)+.5-360)*ratio+iw/2
    index = np.flatnonzero((q>=0)&(q<iw))
    src = np.maximum(0,q[index]-.5)
    u = np.floor(src).astype(int); v = np.rint((src-u)*256)/256
    top = (h-ih)//2
    enc[top:top+ih,index] = raw[:,u]*(1-v[None,:,None])+raw[:,np.minimum(iw-1,u+1)]*v[None,:,None]
    return enc


def path(label, variant, *, agent=None):
    assert variant!="scan-up"
    src = (SCENES if agent is None else AGENT)/f"{label}-{variant}.animuse-pack"
    with zipfile.ZipFile(src) as a:
        raw = a.read("project.json")
    target = OUT/(f"{label}-{variant}"+("-agentD" if agent else "")+".animuse")
    target.write_bytes(raw)
    return target


def cli(scene, name, low,high, *opts, packed="pair", movie=False):
    dest = OUT/(name+(".mov" if movie else ".zip"))
    base = [str(CLI),str(scene),str(dest),"--range",f"{low}:{high}","--layout",packed]
    if not movie: base += ["--transparent"]
    run = subprocess.run([*base,*opts],capture_output=True,text=True)
    assert run.returncode==0,(name,run.stdout,run.stderr)
    report = json.loads(run.stdout)
    assert (report["first"],report["last"],report["layout"]) == (low,high,packed)
    if not movie:
        with zipfile.ZipFile(dest) as archive:
            assert archive.testzip() is None
            meta = json.loads(archive.read("stereo.json"))
            assert (meta["first"],meta["last"],meta["images"]) == (low,high,report["images"])
            original = json.loads(scene.read_text())
            expected = original["camera"].get("exposure")
            if expected and (expected["angle"]>0 or expected["grain"]>0):
                actual = meta["exposure"]
                assert actual=={"recipe":expected,"space":"per_eye_before_standard_fit_and_layout","sourceFrameRate":[24,1]}
            else: assert "exposure" not in meta
    return dest


def plate(p,side,f):
    with zipfile.ZipFile(p) as a:
        return np.array(Image.open(io.BytesIO(a.read(f"{side}/frame_{f:08d}.tiff"))).convert("RGBA"),dtype=float)


def premul(a):
    return np.concatenate((a[:,:,:3]*a[:,:,3:]/255,a[:,:,3:]),axis=2)


def tiff_bytes(p):
    with zipfile.ZipFile(p) as a:
        return [a.read(i) for i in sorted(a.namelist()) if i.endswith(".tiff")]


def mov_pixels(p,w=W,h=H,frames=13):
    data=subprocess.check_output(["ffmpeg","-v","error","-i",str(p),"-pix_fmt","rgb24","-f","rawvideo","-"])
    return np.frombuffer(data,dtype=np.uint8).reshape(frames,h,2*w,3).astype(float)


peak = peak_color = peak_video = video_rms = peak_fields = 0.
n = nv = nf = discrimination = 0
spill = math.inf
eyes = [("left",-.19),("right",.19)]
for mode in ("parallel","pinhole","oblique"):
    distinct_before = discrimination
    source = path(mode,"agent-target")
    dest = cli(source,mode+"-main",0,12)
    mov = cli(source,mode+"-movie",0,12,packed="sideBySide",movie=True)
    picture = mov_pixels(mov)
    swapped = cli(source,mode+"-swapped",4,4,"--swap")
    zero = cli(source,mode+"-zero",4,4,"--baseline","0")
    assert np.array_equal(plate(zero,"left",4),plate(zero,"right",4))
    off = cli(path(mode,"no-exterior"),mode+"-crop-control",0,0)
    cuts = cli(path(mode,"no-cuts"),mode+"-cut-control",7,7)
    instant = cli(path(mode,"instant"),mode+"-instant-control",4,4)
    for f in range(13):
        wanted = [temporal(mode,offset,f,"agent-target") for _,offset in eyes]
        for i,(side,offset) in enumerate(eyes):
            stored = plate(dest,side,f)
            rgba = premul(stored)
            error = np.abs(rgba-wanted[i])
            assert error[:,:,3].max() <= 6 and error[:,:,:3].max() <= 6.5,(mode,side,f,error.max())
            assert not np.any(stored[stored[:,:,3]==0]), "transparent colors must not leak"
            n += stored.shape[0]*stored.shape[1]
            peak = max(peak,error[:,:,3].max()); peak_color = max(peak_color,error[:,:,:3].max())
            reliable = np.abs(wanted[i][:,:,3]-wanted[1-i][:,:,3])>7
            discrimination += int(np.count_nonzero(reliable))
            assert np.all(error[:,:,3][reliable]<np.abs(rgba[:,:,3]-wanted[1-i][:,:,3])[reliable])
            e = np.abs(picture[f,:,i*W:(i+1)*W]-wanted[i][:,:,:3])
            rmse = np.sqrt(np.mean(e*e))
            assert e.max() <= 18 and rmse <= 2.0,(mode,side,f,e.max(),rmse)
            peak_video=max(peak_video,e.max()); video_rms=max(video_rms,rmse); nv+=e.size
            if f==0:
                removed = premul(plate(off,side,0))
                target = temporal(mode,offset,0,"no-exterior")
                assert np.max(np.abs(removed-target))<=6.5
                change = np.max(rgba[:,0:10,3]-removed[:,0:10,3])
                spill=min(spill,change)
                assert change>6,(mode,side,change)
            if f==4:
                assert np.array_equal(plate(swapped,eyes[1-i][0],4),stored)
                delta = np.max(np.abs(rgba-premul(plate(instant,side,4))))
                assert delta>=4,(mode,side,"a single center sample must not pass",delta)
            if f==7:
                delta=np.max(np.abs(rgba-premul(plate(cuts,side,7))))
                assert delta>25,(mode,side,"negative phase crossed a cut",delta)

    # Require discriminating pixels separately for all three camera
    # models; low-focus frames can genuinely have no >7/255 difference.
    assert discrimination - distinct_before > 1_000, (mode,discrimination-distinct_before)
    scan_source = path(mode,"scan")
    reverse = json.loads(scan_source.read_text())
    reverse["camera"]["exposure"]["readout"] *= -1
    reverse_path = OUT/(mode+"-reverse.animuse")
    reverse_path.write_text(json.dumps(reverse))
    for direction,scene in [("scan",scan_source),("scan-up",reverse_path)]:
        p=cli(scene,mode+"-"+direction,4,4)
        for side,offset in eyes:
            got=premul(plate(p,side,4))
            target=temporal(mode,offset,4,direction)
            err=np.max(np.abs(got-target)); assert err<=6.5,(mode,direction,err)
            peak=max(peak,np.max(np.abs(got[:,:,3]-target[:,:,3])))
            n+=W*H
    grain=cli(path(mode,"grain"),mode+"-grain",4,4,"--baseline","0")
    assert np.array_equal(plate(grain,"left",4),plate(grain,"right",4)), "a fixed film seed remains deterministic at zero baseline"
    for side,offset in eyes:
        expected=temporal(mode,offset,4,"grain")
        raster=plate(grain,side,4)
        assert np.max(np.abs(raster[:,:,3]-temporal(mode,0,4,"grain")[:,:,3]))<=6.0
        assert not np.array_equal(raster[:,:,:3],plate(zero,side,4)[:,:,:3])
    if mode!="oblique":
        close=cli(path(mode,"sharp"),mode+"-sharp",4,4)
        for side,offset in eyes:
            assert np.max(np.abs(premul(plate(close,side,4))-temporal(mode,offset,4,"sharp")))<=6.5
            n+=W*H
        for scale in (.5,.75):
            reduced=cli(source,mode+f"-size-{scale}",4,4,"--scale",str(scale))
            for side,offset in eyes:
                a=premul(plate(reduced,side,4)); b=temporal(mode,offset,4,"agent-target",round(W*scale),round(H*scale))
                assert np.max(np.abs(a-b))<=6.5
                n+=a.shape[0]*a.shape[1]

    if mode=="pinhole":
        # Check real scanline order, not repeated progressive rows.
        # PAL frame 7 straddles the authored hard cut. NTSC frame 5
        # straddles the independent receiver color switch.
        for standard,frame,clock in [("palI",7,25),("ntscI",5,30000/1001)]:
            woven = cli(source,mode+"-"+standard,frame,frame,"--standard",standard)
            for side,offset in eyes:
                a=fitted(mode,offset,frame*24/clock,standard)
                b=fitted(mode,offset,(frame+.5)*24/clock,standard)
                parity = 1 if standard=="palI" else 0
                expected=a.copy(); expected[parity::2]=b[parity::2]
                measured=premul(plate(woven,side,frame))
                assert np.max(np.abs(a-b))>5, "two fields need different subframe images"
                err=np.abs(measured-expected)
                assert err.max()<=7.5,(standard,side,err.max())
                peak_fields=max(peak_fields,err.max()); nf+=err.shape[0]*err.shape[1]

    if mode=="parallel":
        left,right=(plate(dest,side,4) for side,_ in eyes)
        packed=cli(source,mode+"-packed",4,4,"--channels")
        for alpha,side in [(left,"left"),(right,"right")]:
            assert np.array_equal(alpha[:,:,3],plate(packed,side+"/A",4)[:,:,0])
        yy,xx=np.indices((H,W))
        for layout in ("sideBySide","topBottom","rows","columns","anaglyph","checker"):
            target=plate(cli(source,mode+"-"+layout,4,4,packed=layout),layout,4)
            if layout in ("sideBySide","topBottom"):
                assert np.array_equal(target,np.concatenate((left,right),axis=int(layout=="sideBySide")))
            elif layout=="anaglyph":
                a=np.maximum(left[:,:,3],right[:,:,3])
                desired=np.stack([left[:,:,0]*left[:,:,3],right[:,:,1]*right[:,:,3],right[:,:,2]*right[:,:,3]],axis=-1)/np.maximum(1,a[:,:,None])
                assert np.array_equal(target[:,:,3],a) and np.max(np.abs(target[:,:,:3]-desired))<=2.6
            else:
                slot={"rows":yy,"columns":xx,"checker":xx+yy}[layout]
                assert np.array_equal(target,np.where((slot%2)[:,:,None],right,left))

    if AGENT is not None:
        for route in ("chat","agent"):
            p=path(mode,route,agent=True)
            validated=cli(p,mode+"-"+route+"-timeline",0,12)
            assert tiff_bytes(validated)==tiff_bytes(dest),"actual packed edits must exactly reproduce all calibrated eyes"
            if route=="agent":
                rendered=cli(p,mode+"-"+route+"-mov",0,12,packed="sideBySide",movie=True)
                assert np.array_equal(mov_pixels(rendered),picture)

assert spill>6
print(f"PASS {n:,} stereo temporal TIFF positions, peak alpha {peak:.3f}/255, color {peak_color:.3f}/255; "
      f"{nv:,} decoded Photo-JPEG RGB samples, peak {peak_video:.3f}/255, max frame eye RMS {video_rms:.3f}/255; "
      f"{nf:,} PAL/NTSC field positions, peak {peak_fields:.3f}/255; {discrimination:,} wrong-eye controls; "
      f"unclipped exterior >= {spill:.0f}/255. Global + rolling + held + grain, seven layouts and channels. "
      f"Saved chat / Agent reopen: {'verified' if AGENT else 'not requested'}. CPU reference; not Metal.")
