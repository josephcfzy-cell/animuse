#!/usr/bin/env python3
"""Independent 24/1.001 and 30/1.001 SIGTERM + resume, optical/audio oracle."""
import array
import base64
import io
import json
import math
import sys
import wave
import zipfile
from pathlib import Path
import Recovery
base=Recovery.base

# (picture source, picture in, duration, sound source, sound in, J, L, attack, release, gain)
# Cut 4 changes only picture; cut 5 changes only source-audio in-point.
CUTS=[(0,5,18,0,5,0,5,3,3,.62), (2,14,15,2,14,4,6,4,4,.51),
      (1,11,8,1,11,0,0,0,0,0), (1,29,17,0,24,4,4,3,3,.73),
      (2,13,17,2,20,3,2,4,3,.56)]
FRAMES=sum(row[2] for row in CUTS)
SOURCE_LENGTH=64

def clock(frame,nominal):
    rate=nominal*1000
    units=(abs(frame)*48000*1001+rate//2)//rate
    return units if frame>=0 else -units

def tone(index,frame):
    # Nonperiodic amplitude makes an accidentally rounded source offset,
    # phase reset or extra zero-padding visible in independently mixed PCM.
    hz,extra=(391,697) if index==0 else (829,1217)
    env=.67+.3*math.sin(frame/(2513 if index==0 else 1847))
    return round(env*(9100*math.sin(math.tau*hz*frame/48000)+1700*math.sin(math.tau*extra*frame/48000)))

def write(path,doc,wav):
    with zipfile.ZipFile(path,'w',compression=zipfile.ZIP_STORED) as z:
        z.writestr('project.json',json.dumps(doc,separators=(',',':')))
        if wav is not None: z.writestr('audio/cue.wav',wav)

def fixture(root,nominal):
    picture=[]
    voices=[]
    files=[]
    for index in range(3):
        path=base.fixture(root,index,SOURCE_LENGTH,nominal)
        with zipfile.ZipFile(path) as z: doc=json.loads(z.read('project.json'))
        num=1000*nominal
        doc.update(version=2,frameRateDenominator=1001,duration=SOURCE_LENGTH*1001/num)
        doc['layers'][0]['anim']['x']['keys'][-1]['time']=(SOURCE_LENGTH-1)*1001/num
        # White marker moves on the exact authored source clock. No exposure
        # or grain mask may make an off-by-one colour/position look plausible.
        doc['camera'].pop('exposure')
        wav=None
        if index!=1:
            samples=clock(SOURCE_LENGTH,nominal)
            pcm=array.array('h')
            for f in range(samples):
                s=tone(index,f)
                pcm.extend((s,0) if index==0 else (0,s))
            if sys.byteorder!='little': pcm.byteswap()
            sink=io.BytesIO()
            with wave.open(sink,'wb') as out:
                out.setparams((2,2,48000,samples,'NONE','not compressed'))
                out.writeframes(pcm.tobytes())
            wav=sink.getvalue()
            doc['audio']['duration']=samples/48000
        write(path,doc,wav)
        picture.append(doc); voices.append(wav); files.append(path)
    host=picture[0]
    sources=[dict(name=f'Source {k}',frames=SOURCE_LENGTH,hasAudio=k==2,
                  pack=base64.b64encode(files[k].read_bytes()).decode('ascii')) for k in [1,2]]
    cuts=[]
    for q,(ps,pf,count,ss,sf,j,l,attack,release,gain) in enumerate(CUTS):
        src,begin=(ss,sf) if q==3 else (ps,pf)
        cut=dict(source=src,start=begin,count=count,scene=f'Beat {q+1}',gain=gain,
                 lead=j,tail=l,fadeIn=attack,fadeOut=release)
        if q==3: cut['pictureTake']=dict(source=ps,offset=pf-begin)
        if q==4: cut['soundTake']=dict(source=ss,offset=sf-begin,limit=SOURCE_LENGTH)
        cuts.append(cut)
    host['filmMaster']=dict(fps=nominal,frameRateDenominator=1001,sources=sources,cuts=cuts)
    result=root/'Master.animuse-pack'
    write(result,host,voices[0])
    return result

def oracle(nominal,movie):
    w,h=Recovery.timing(movie,FRAMES,nominal,1001)
    rgb=base.decode(movie,'-map','0:v:0','-pix_fmt','rgb24','-fps_mode','passthrough','-f','rawvideo')
    n=clock(FRAMES,nominal)
    mixed=[0.0]*(2*n)
    at=0
    errors=[]
    boundaries=[0]
    for ps,pf,frames,ss,sf,j,l,attack,release,gain in CUTS:
        for frame in range(frames):
            start=(at+frame)*w*h*3
            pixel=rgb[start:start+3]
            base.check(pixel[ps]>max(pixel[(ps+1)%3],pixel[(ps+2)%3])+45,('bad picture source',at+frame))
            row=rgb[start+(h//2)*w*3:start+(h//2+1)*w*3]
            stamp=[x for x in range(w) if min(row[3*x:3*x+3])>210]
            base.check(len(stamp)>6,('missing moving source stamp',at+frame))
            errors.append(abs(sum(stamp)/len(stamp)+.5-(20+(w-40)*(pf+frame)/(SOURCE_LENGTH-1))))
        lo,hi=clock(at-j,nominal),clock(at+frames+l,nominal)
        a,r=clock(at-j+attack,nominal),clock(at+frames+l-release,nominal)
        offset=clock(sf-at,nominal)
        if gain>0:
            for sample in range(max(0,lo),min(n,hi)):
                pair=2*sample+(ss==2)
                weight=min(1,(sample-lo)/(a-lo-1) if attack else 1,(hi-sample-1)/(hi-r-1) if release else 1)
                mixed[pair]+=gain*tone(ss,sample+offset)*weight
        at+=frames
        boundaries.append(clock(at,nominal))
    base.check(max(errors)<2,('source frame phase after resume',max(errors)))
    decoded=base.pcm(movie,n)
    corr=[base.correlation(decoded[c::2],mixed[c::2]) for c in [0,1]]
    base.check(min(corr)>.995,('wrong source stem, channel, fade, J/L or rational phase',corr))
    # Both channels must straddle a real recovered cut (J before, L after).
    for a,b in [(16,17),(19,20),(38,39),(57,58),(59,60)]:
        for channel in [0,1]:
            actual=decoded[2*clock(a,nominal)+channel:2*clock(b,nominal):2]
            base.check(base.rms(actual)>120,('missing recovered J/L overlap',a,b,channel))
    return dict(absolutePCMBoundaries=boundaries,decodedAACCorrelation=[round(v,7) for v in corr],
                maxSourceMarkerErrorPx=round(max(errors),5),twoSidedJLStereoWindows=5,checkedPictureFrames=len(errors))

def main(cli,root):
    root.mkdir(parents=False)
    reports=[]
    for nominal in (24,30):
        d=root/str(nominal); d.mkdir()
        source=fixture(d,nominal)
        rec=d/'recovery'
        result=Recovery.main(cli,source,rec,nominal=nominal,denominator=1001,frames=FRAMES,cut_count=len(CUTS))
        result.update(oracle(nominal,rec/'resume'/'Animuse-Master.mp4'))
        reports.append(result)
        print('PASS rational master resume + independent J/L oracle',json.dumps(result,sort_keys=True),flush=True)
    (root/'proof.json').write_text(json.dumps(reports,indent=2)+'\n')

if __name__=='__main__':
    main(*(Path(x).resolve() for x in sys.argv[1:]))
