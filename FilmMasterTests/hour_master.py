#!/usr/bin/env python3
"""Optional full one-hour EDL exercise. 96x54 stresses clocks, not resolution."""
from pathlib import Path
import sys,zipfile,json,subprocess,base64
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'ReelRenderTests'))
from hour import make,sound
from verify import timing,stream,sha,check,correlation,sine,rms

def build(root):
    root.mkdir(parents=True,exist_ok=False)
    src=[make(root,i) for i in range(3)]
    with zipfile.ZipFile(src[0]) as z:
        project=json.loads(z.read('project.json'))
        current=z.read('audio/cue.wav')
    clips=[(2,0,14400),(1,0,28800),(2,14400,14400),(0,0,28800)]
    sources=[dict(name='Source '+str(i),frames=28800,hasAudio=i!=1,pack=base64.b64encode(src[i].read_bytes()).decode()) for i in [1,2]]
    cuts=[dict(source=i,start=f,count=n,scene='Sequence '+str(i),gain=1,lead=0,tail=0,fadeIn=0,fadeOut=0) for i,f,n in clips]
    project['filmMaster']=dict(fps=24,sources=sources,cuts=cuts)
    file=root/'Hour-Master.animuse-pack'
    with zipfile.ZipFile(file,'w',compression=zipfile.ZIP_STORED) as z:
        z.writestr('audio/cue.wav',current)
        z.writestr('project.json',json.dumps(project))
    return file

def prove(root):
    file=root/'out'/'Animuse-Master.mp4'
    check(timing(file,86400,24)==(96,54),'descriptor or time base')
    audio=stream(file)[1]
    check(audio['time_base']=='1/48000' and audio['duration_ts']==172800000 and audio['start_pts']==0,'audio clock')
    frames=0
    max_error=0
    with subprocess.Popen(['ffmpeg','-nostdin','-v','error','-xerror','-threads','1','-i',str(file),
                           '-map','0:v:0','-vf','crop=96:2:0:26','-pix_fmt','rgb24','-fps_mode','passthrough',
                           '-f','rawvideo','-'],stdout=subprocess.PIPE) as p:
        for bg,start,length in [(2,0,14400),(1,0,28800),(2,14400,14400),(0,0,28800)]:
            for f in range(start,start+length):
                pixels=p.stdout.read(96*2*3)
                check(len(pixels)==96*2*3,'EOF before last display frame')
                x=10+76*f/28800
                rgb=pixels[:3] if x>48 else pixels[-3:]
                check(rgb[bg]>max(rgb[(bg+1)%3],rgb[(bg+2)%3])+40,('source out of order',frames,rgb))
                if frames%24==0:
                    xs=[i for i in range(96) if min(pixels[3*i:3*i+3])>210]
                    check(len(xs)>8,'marker missing')
                    max_error=max(max_error,abs(sum(xs)/len(xs)+0.5-x))
                frames+=1
        check(not p.stdout.read(1) and p.wait()==0,'extra display frames')
    check(max_error<=2.0,('untrimmed or shifted source',max_error))
    matches=[]
    for second,hz,channel in [(0,880,1),(2400,440,0)]:
        raw=sound(file,second)
        c=correlation(raw[channel][2048:],[sine(i,hz) for i in range(2048,24000)])
        check(c>.99 and rms(raw[1-channel][2048:])<5,('tone',second,c))
        matches.append(round(c,6))
    for second in [599,600,1799,1800,2399,3599]:
        check(max(map(rms,sound(file,second)))<3,('silent interval',second))
    report=dict(frames=frames,size=[96,54],fps=24,minutes=60,sourceIndices=[2,1,2,0],startFrames=[0,14400,43200,57600],
                maxMarkerErrorPx=round(max_error,4),checkedMarkerSeconds=3600,stereoSamples=172800000,
                cutCuesSeconds=[0,2400],cueCorrelation=matches,engine="Swift animuse-reel --master, Cairo + FFmpeg, NOT Apple Metal",
                sourceSHA256=sha(root/'Hour-Master.animuse-pack'),videoSHA256=sha(file))
    (root/'Hour-proof.json').write_text(json.dumps(report,indent=2,sort_keys=True)+'\n')
    print('PASS',json.dumps(report,sort_keys=True))
if __name__=='__main__':
    root=Path(sys.argv[2]).resolve()
    if sys.argv[1]!='--verify':
        source=build(root)
        subprocess.run([sys.argv[1],'--master','--output',str(root/'out'),str(source)],check=True)
    prove(root)
