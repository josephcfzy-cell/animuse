#!/usr/bin/env python3
"""Open the actual Swift renderer output using independent FFmpeg & Pillow decoders."""
import io
import json
import os
import signal
import subprocess as sp
import sys
import time
import wave
import zipfile
from fractions import Fraction
from pathlib import Path
from tempfile import TemporaryDirectory
import numpy as np
from PIL import Image

binary, fixture, root = map(lambda x:Path(x).resolve(),sys.argv[1:4])
root.mkdir(parents=True,exist_ok=True)
assert not list(root.iterdir())
baseline = json.loads(fixture.read_bytes())
checks = 0

def check(b,why):
    global checks
    if not b: raise AssertionError(why)
    checks += 1

def capture(args,code=0):
    p = sp.run(args,capture_output=True,timeout=60)
    check(p.returncode == code,(list(map(str,args)),code,p.returncode,p.stderr[-1000:],p.stdout[:500]))
    return p.stdout

def run(manifest,dest,code=0,dry=False):
    args = [binary,'--manifest',manifest,'--output',dest] + (['--dry-run'] if dry else [])
    return [json.loads(row) for row in capture(args,code).splitlines()]

def make(name,content):
    name.write_text(json.dumps(dict(version=1,jobs=content),indent=2)+'\n')
    return name

def rational(rate,n):
    return (n*48_000*rate.denominator + rate.numerator//2)//rate.numerator

def wavbytes(sr=48000):
    t=np.arange(sr*2,dtype='float64') / sr
    # Two non-periodic evolving tones make ±one frame shifts fail correlation.
    l=np.sin(2*np.pi*(313*t+191*t*t))*.45
    r=np.sin(2*np.pi*(873*t-122*t*t))*.33
    a=(32767*np.stack([l,r],axis=1)).astype('<i2')
    data=io.BytesIO()
    with wave.open(data,'wb') as w:
        w.setparams((2,2,sr,len(a),'NONE','none')); w.writeframes(a.tobytes())
    return data.getvalue(),a

def pack(path,rate,content,name='Stem.wav',declared=None):
    raw=baseline.copy()
    if rate.denominator==1001:
        raw.update(version=2,fps=rate.numerator//1000,frameRateDenominator=1001)
    else:
        raw.update(fps=rate.numerator)
    raw['audio']=dict(fileName=declared or name,displayName='Editorial stem',duration=2)
    with zipfile.ZipFile(path,'w',compression=zipfile.ZIP_STORED) as z:
        z.writestr('project.json',json.dumps(raw))
        if content is not None: z.writestr('audio/'+name,content)

def probe(file):
    return json.loads(capture(['ffprobe','-v','error','-of','json','-show_entries',
      'stream=codec_type,codec_name,width,height,duration_ts,time_base,nb_frames,start_pts,sample_rate,avg_frame_rate:frame=media_type,pts',
      file]))

def assert_movie(file,row,reference=None,expectMotion=True):
    rate = Fraction(row['frameClock'])
    count = row['last'] - row['first'] + 1
    p=probe(file)
    video,*audio=p['streams']
    vf=[f['pts'] for f in p['frames'] if f['media_type']=='video']
    check(video['codec_name']=='h264' and row['video']=='h264' and int(video['nb_frames'])==count and len(vf)==count,
          'H264 count')
    check(vf==[n*rate.denominator for n in range(count)],'all frame timestamps')
    check(Fraction(video['avg_frame_rate'])==rate and int(video['duration_ts'])==count*rate.denominator,
          'duration and exact average frame rate')
    check((video['width'],video['height'])==(row['width'],row['height']) and row['height']%2==0 and row['width']%2==0,
          'exact padded dimensions')
    raw=capture(['ffmpeg','-v','error','-i',file,'-map','0:v:0','-pix_fmt','rgb24','-f','rawvideo','-'])
    frames=np.frombuffer(raw,dtype=np.uint8).reshape([count,row['height'],row['width'],3])
    check(np.std(frames)>10,'not black')
    if expectMotion:
        check((frames[0] != frames[-1]).mean()>.03,'animated frames')
    check(len(audio)==int(row['audio']),'sound track policy')
    report=dict(output=file.name,clock=str(rate),frames=len(vf),firstPTS=vf[0],lastPTS=vf[-1],pixels=str(frames.shape))
    if row['audio']:
        start,end=rational(rate,row['first']),rational(rate,row['last']+1)
        n=end-start
        check(audio[0]['codec_name']=='aac' and audio[0]['sample_rate']=='48000' and audio[0]['start_pts']==0,'AAC stream')
        check((row['sourceSample'],row['samples'])==(start,n) and abs(audio[0]['duration_ts']-n)<=1,'fractional PCM interval')
        pcm=capture(['ffmpeg','-v','error','-i',file,'-map','0:a:0','-ac','2','-ar','48000','-f','s16le','-'])
        samples=np.frombuffer(pcm,dtype='<i2').reshape([-1,2])[:n]
        check(len(samples)>=n-1,'actual PCM decode')
        report.update(sourceSample=start,samples=n)
        if reference is not None:
            ref=reference[start:end]
            if len(ref):
                corr=[float(np.corrcoef(samples[:len(ref),k],ref[:,k])[0,1]) for k in (0,1)]
                # Two AAC frames have substantial edge-window transients. For
                # long cuts require an exact zero-lag maximum and >99.5%.
                short = len(ref)<4096
                lag=[int(np.argmax([np.corrcoef(np.roll(samples[:len(ref),k],s),ref[:,k])[0,1]
                                    for s in range(-4,5)]))-4 for k in (0,1)]
                check(min(corr)>(.96 if short else .995),('stereo content aligned',corr))
                check(max(map(abs,lag))<=int(short),('sample alignment',lag))
                report['correlation']=corr
                report['peakLagSamples']=lag
            if end > len(reference)+3500:
                tail=samples[max(0,len(reference)-start)+2048:]
                check(np.max(np.abs(tail.astype(int)))<12,'short track padded, not repeated')
    return report,frames

wav,source=wavbytes()
pcm= root/'Source.wav'
pcm.write_bytes(wav)
m4a=root/'Source.m4a'
capture(['ffmpeg','-v','error','-i',pcm,'-c:a','aac','-b:a','192k',m4a])
jobs=[]
for rate,first,last,sc in [(Fraction(24000,1001),3,29,1),(Fraction(30000,1001),2,37,1),
                           (Fraction(60000,1001),17,151,.75),(Fraction(24),0,0,.5),(Fraction(30),62,74,1)]:
    file=root/('Clock-'+str(rate).replace('/','-')+'.animuse-pack')
    pack(file,rate,wav)
    jobs.append(dict(source=file.name,format='mp4',first=first,last=last,scale=sc,audio=True,expectClock=str(rate)))
pack(root/'Dialogue.animuse-pack',Fraction(24),m4a.read_bytes(),'Stem.m4a')
jobs += [
 dict(source='Dialogue.animuse-pack',format='mp4',audio=True,first=4,last=23),
 dict(source=jobs[1]['source'],format='mp4',audio=False,first=2,last=37),
 dict(source=jobs[1]['source'],format='jpg',frame=2,scale=0.5,quality=92),
 dict(source=jobs[1]['source'],format='tiff',frame=37,transparent=True),
]
pcm.unlink(); m4a.unlink()
manifest=make(root/'Jobs.json',jobs)
dest=root/'Delivery'
preview=run(manifest,dest,dry=True)
check(not dest.exists(),'dry run never creates output')
outputs=run(manifest,dest)
check(len(outputs)==len(jobs),'one result per job')
check([q['output'] for q in preview]==[q['output'] for q in outputs],'same names as preflight')
check(all(q['ok'] for q in outputs),'all jobs published')
checksums=[];report=[]
for i,r in enumerate(outputs):
    file=dest/r['output']; data=file.read_bytes();checksums.append(data)
    if r['format']=='mp4':
        check(r['mode']=='verified','movie postflight')
        results,frames=assert_movie(file,r,source if i<=5 else None,expectMotion=i not in [3,4])
        report.append(results)
        if i==1:
            original=frames.copy()
            # Native 2-second layout reference: bone-bound red feature travels
            # from left to right. Confirm the first and last frames differ.
            mask=(frames[:,:97,:161,0]>185)&(frames[:,:97,:161,1]<78)&(frames[:,:97,:161,2]<120)
            centres=[float(np.where(z)[1].mean()) for z in mask]
            check(centres[-1] - centres[0]>28,'expected red image movement')
            check(np.min(np.diff(centres[:27]))>-.8,'no reversed or scrambled source frames')
        if i==6: check(np.array_equal(original,frames),'silent and sounded cuts have the same picture')
    else:
        img=Image.open(file)
        check(img.size == ((80,48) if i==7 else (161,97)),'independent still sizes')
        if i==8: check(img.convert('RGBA').getpixel((10,26))[-1]==0,'proof alpha')
check(all(not r['ok'] for r in run(manifest,dest,1)),'no replacement')
check([ (dest/r['output']).read_bytes() for r in outputs]==checksums,'byte-identical after refused retry')
(root/'Preflight.json').write_text(json.dumps(preview,indent=2)+'\n')
(root/'Results.json').write_text(json.dumps(outputs,indent=2)+'\n')
(root/'Decoded.json').write_text(json.dumps(report,indent=2)+'\n')

with TemporaryDirectory(dir=root) as t:
    folder=Path(t)
    for invalid in [dict(audio='true'),dict(extra=True),dict(source='../Source.animuse-pack'),dict(frame=1),
                    dict(transparent=True),dict(loose=False),dict(split=True),dict(quality=95),
                    dict(audio=None),dict(first=-1),dict(last=None),dict(scale=.25),dict(expectClock='23.976')]:
        m=make(folder/'invalid.json',[{**jobs[1],**invalid}])
        run(m,folder/'never',2)
        check(not (folder/'never').exists(),'invalid movie recipe creates nothing')
    local=folder/'Local.animuse-pack'
    pack(local,Fraction(30000,1001),wav)
    needed={**jobs[1],'source':local.name}
    copy=folder/'Wrong.animuse-pack';pack(copy,Fraction(30000,1001),wav,declared='Other.wav')
    corrupt=folder/'Corrupt.animuse-pack';pack(corrupt,Fraction(30000,1001),b'#EXTM3U\nhttps://invalid.test/song.mp3\n')
    empty=folder/'Empty.animuse-pack';pack(empty,Fraction(30000,1001),None)
    broken=make(folder/'mixed.json',[
        {**needed,'expectClock':'24'},{**needed,'last':99999},{**needed,'source':copy.name},
        {**needed,'source':corrupt.name},{**needed,'source':empty.name},
        dict(source=local.name,format='svg',frame=3)])
    mixed=run(broken,folder/'mixed',1)
    check([r['ok'] for r in mixed]==[False]*5+[True],'no retime, missing or mislabeled tracks; independent success survives')
    check(len(list((folder/'mixed').iterdir()))==1,'bad movie jobs do not leak scratch files')
    # An actual process and actual encoder, no injected cancellation switch.
    stop=make(folder/'stop.json',[
        dict(source=local.name,format='svg',frame=1),
        dict(source=local.name,format='mp4',audio=True,first=0,last=1500)])
    cancel=folder/'cancel'
    process=sp.Popen([binary,'--manifest',stop,'--output',cancel],stdout=sp.PIPE,stderr=sp.DEVNULL)
    try:
        end=time.monotonic()+15
        while time.monotonic()<end and process.poll() is None and not list(cancel.glob('.movie-*/movie.mp4')):
            time.sleep(.008)
        check(process.poll() is None and list(cancel.glob('.movie-*/movie.mp4')),'cut has entered real encode')
        process.send_signal(signal.SIGTERM)
        stdout=process.communicate(timeout=15)[0]
        check(process.returncode==130 and json.loads(stdout.splitlines()[-1])['error']=='cancelled','real cancellation status')
        check([p.suffix for p in cancel.iterdir()]==['.svg'],'only the earlier approved job survives cancellation')
    finally:
        if process.poll() is None: process.kill(); process.wait()

if len(sys.argv)>4:
    # Optional exact immutable output emitted by StudioChatTests/RenderPlan.
    ai=Path(sys.argv[4]).resolve()
    check((ai/'Scene.animuse-pack').is_file(),'AI evidence present')
    aiOut=root/'AI-Delivery'
    pre=run(ai/'Jobs.json',aiOut,dry=True)
    check(not aiOut.exists(),'AI dry run has no side effects')
    replay=run(ai/'Jobs.json',aiOut)
    check(len(replay)==3 and [r['format'] for r in replay]==['mp4','jpg','tiff'],'AI handoff replayed as-is')
    with zipfile.ZipFile(ai/'Scene.animuse-pack') as z:
        with wave.open(io.BytesIO(z.read('audio/Pulse.wav')),'rb') as w:
            stem=np.frombuffer(w.readframes(w.getnframes()),dtype='<i2')
    row=replay[0]
    actual,frames=assert_movie(aiOut/row['output'],row,np.stack([stem,stem],axis=1),expectMotion=False)
    check(np.sum(np.any(frames[0]!=frames[1],axis=-1))>100,'actual switched mouth')
    (root/'AI-Replay.json').write_text(json.dumps(dict(preflight=pre,results=replay,decoded=actual),indent=2)+'\n')
print('PASS mixed delivery:',checks,'checks,',len(report),'movies,',sum(r['frames'] for r in report),'decoded video frames;',
      'stereo AAC, exact rational timestamps, missing audio rejection, no overwrite, SIGTERM cleanup',
      '+ AI handoff replay' if len(sys.argv)>4 else '')
