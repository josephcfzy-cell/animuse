#!/usr/bin/env python3
"""Generate independent EDL fixtures, then check every display frame and sample."""
from pathlib import Path
import sys, json, subprocess, array, os, math, zipfile, io, wave, struct, zlib
sys.path.insert(0,str(Path(__file__).resolve().parents[1] / 'ReelRenderTests'))
import verify as base

def make(root):
    root.mkdir(parents=True,exist_ok=True)
    for shot in range(3):
        source = base.fixture(root,shot,64)
        if shot != 1:
            with zipfile.ZipFile(source) as z, wave.open(io.BytesIO(z.read("audio/cue.wav")),"rb") as w:
                (root/("zero.s16" if shot == 0 else "two.s16")).write_bytes(w.readframes(w.getnframes()))
    for tag,kwargs in [('wrong',dict(frames=64,fps=24)),('short',dict(frames=5)),('stale',dict(frames=64,stale=True))]:
        tmp = root/tag
        tmp.mkdir(exist_ok=True)
        base.fixture(tmp,2,**kwargs).replace(root/(tag+".animuse-pack"))

def reference_pcm(root):
    def sample(frame): return (frame * 48000 + 14)//29
    def signed(frame): return sample(abs(frame))*(1 if frame>=0 else -1)
    n = sample(75)
    pcm = [0]*(n*2)
    # Plan is specified independently of Swift's serialized edit decisions.
    for start,duration,origin,gain,pre,post,attack,release,channel,tone in [
        (0,22,4,.65,0,4,3,7,0,440),(22,19,11,.42,3,5,7,5,1,880),(59,16,34,.75,2,0,3,2,0,440)]:
        t0,t1 = sample(start-pre),sample(start+duration+post)
        a,r = sample(start-pre+attack),sample(start+duration+post-release)
        for k in range(t0,t1):
            envelope = min(1,(k-t0)/(a-t0-1),(t1-k-1)/(t1-r-1))
            value = base.sine(k+signed(origin-start),tone)*gain*envelope
            pcm[2*k+channel] = int(math.copysign(math.floor(abs(value)+.5),value))
    with wave.open(str(root/'Mixed.wav'),'rb') as sound:
        base.check((sound.getnframes(),sound.getnchannels(),sound.getframerate(),sound.getsampwidth()) == (n,2,48000,2),'mixed WAV clock')
        mix=array.array('h',sound.readframes(n))
        if sys.byteorder != 'little': mix.byteswap()
    max_delta = max(abs(a-b) for a,b in zip(mix,pcm))
    base.check(max_delta<=1,'PCM routing or envelope error')
    return mix, max_delta

def verify_legacy_zip(root):
    """Recreate the pre-lift stored writer byte-for-byte independently."""
    local, directory = bytearray(), bytearray()
    entries = [(b'drawing.txt', "Animuse 测试".encode()),(b'stream.bin',bytes(i%251 for i in range(257)))]
    time = (3<<11)+(4<<5)+3
    date = (20<<9)+(1<<5)+2
    for name,data in entries:
        crc = zlib.crc32(data)
        directory += struct.pack("<IHHHHHHIIIHHHHHII",0x02014b50,20,20,0x800,0,0,0x21,
                                 crc,len(data),len(data),len(name),0,0,0,0,0,len(local))+name
        local += struct.pack("<IHHHHHIIIHH",0x04034b50,20,0x800,0,time,date,
                             crc,len(data),len(data),len(name),0)+name+data
    footer = struct.pack("<IHHHHIIH",0x06054b50,0,0,2,2,len(directory),len(local),0)
    expected = local+directory+footer
    proof = (root/'LegacyZipFixture.zip').read_bytes()
    base.check(proof == expected, 'legacy in-memory/streaming ZIP CRC, local headers, offsets and footer changed')
    with zipfile.ZipFile(io.BytesIO(proof)) as z:
        base.check(z.namelist() == [n.decode() for n,d in entries] and all(z.read(n.decode())==d for n,d in entries),
                   'legacy ZIP fails independent standard reader')
    return len(proof)

def prove(tool,root):
    base.check(not (root/'run').exists(),'choose empty scratch')
    legacy_zip_bytes=verify_legacy_zip(root)
    def invoke(label,source="Master",options=(),ok=True):
        out=root/label
        cmd=[str(tool),'--master','--output',str(out),*options,str(root/(source+'.animuse-pack'))]
        p=subprocess.run(cmd,capture_output=True,text=True,timeout=180)
        if ok:
            base.check(p.returncode==0,(p.stdout,p.stderr))
            return out/'Animuse-Master.mp4',[json.loads(s) for s in p.stdout.splitlines()]
        base.check(p.returncode!=0 and (not out.exists() or not list(out.iterdir())),(p.stdout,p.stderr))
    mix,delta=reference_pcm(root)
    before=base.sha(root/'Master.animuse-pack')
    movie,rows=invoke('run')
    base.check([x['frame'] for x in rows[:-1]] == [0,22,31,41,59],'boundary offset')
    base.check([x['sourceFrame'] for x in rows[:-1]] == [4,11,20,8,34],'trim offset')
    base.check(rows[-1]['frames']==75 and rows[-1]['stereoSampleFrames']==len(mix)//2,'cli report')
    w,h=base.timing(movie,75,29)
    bgra=base.decode(movie,'-map','0:v:0','-pix_fmt','rgb24','-fps_mode','passthrough','-f','rawvideo')
    position=[]
    frame=0
    for source,origin,length in [(0,4,22),(2,11,19),(1,8,18),(0,34,16)]:
        for k in range(origin,origin+length):
            i=frame*w*h*3
            rgb=bgra[i:i+3]
            base.check(rgb[source] > max(rgb[(source+1)%3],rgb[(source+2)%3])+45,'colour at frame '+str(frame))
            row=bgra[i+(h//2)*w*3:i+(h//2+1)*w*3]
            white=[j for j in range(w) if min(row[j*3:j*3+3])>210]
            base.check(len(white)>6,("missing source marker",frame))
            pos=sum(white)/len(white)+.5
            position.append(abs(pos-(20+(w-40)*k/63)))
            frame+=1
    base.check(max(position)<2.0, ('wrong source frame',max(position)))
    decoded=base.pcm(movie,len(mix)//2)
    corr=[base.correlation(decoded[i::2],mix[i::2]) for i in [0,1]]
    base.check(min(corr)>.995, ('AAC channels shifted',corr))
    f=lambda n: base.sample(n,29)
    # J and L overlaps straddle the visual cut. The middle green shot
    # begins with the blue tail and ends with the red pre-roll.
    for start,end,ch in [(20,21,0),(20,21,1),(23,24,0),(23,24,1),(42,43,1),(58,59,0)]:
        base.check(base.rms(decoded[2*f(start)+ch:2*f(end):2])>100,('lost cross-cut audio',start,ch))
    base.check(base.rms(decoded[2*f(48):2*f(55)])<3,'middle is not silent')
    other,_=invoke('presplit',source="BeforeSplit")
    base.check(base.hashes(other)==base.hashes(movie),'split changes decoded pictures')
    base.check(base.pcm(other,len(mix)//2)==decoded,'split changes decoded audio')
    # This retake changes only the first cut's pictures (red -> blue),
    # while the original red sound keeps its offset and J/L envelope.
    retake,take_rows=invoke('retake',source='Retake')
    base.check(base.timing(retake,75,29)==(w,h),'retake timing')
    base.check([x['frame'] for x in take_rows[:-1]] == [0,22,31,41,59],'retake cut boundaries')
    base.check([x['source'] for x in take_rows[:-1]] == [2,2,2,1,0],'retake picture sources')
    base.check([x['sourceFrame'] for x in take_rows[:-1]] == [17,11,20,8,34],'retake picture frame address')
    base.check(base.pcm(retake,len(mix)//2)==decoded,'retake changed one AAC sample')
    base.check((root/'Retake.wav').read_bytes() == (root/'Mixed.wav').read_bytes(),'retake changed PCM file')
    alternate=base.decode(retake,'-map','0:v:0','-pix_fmt','rgb24','-fps_mode','passthrough','-f','rawvideo')
    retake_error=[]
    for frame_no in range(75):
        index=frame_no*w*h*3
        if frame_no < 22:
            pixel=alternate[index:index+3]
            base.check(pixel[2]>max(pixel[0],pixel[1])+45,'wrong alternate at '+str(frame_no))
            row=alternate[index+(h//2)*w*3:index+(h//2+1)*w*3]
            white=[j for j in range(w) if min(row[j*3:j*3+3])>210]
            base.check(len(white)>6,('missing alternate frame stamp',frame_no))
            retake_error.append(abs(sum(white)/len(white)+.5-(20+(w-40)*(17+frame_no)/63)))
        else:
            af,bf=alternate[index:index+w*h*3],bgra[index:index+w*h*3]
            # Predictive coding can change a few LSBs after a content edit.
            # Test decoded neighboring frames against the same presented clock.
            errors=[abs(x-y) for x,y in zip(af,bf)]
            base.check(sum(errors)/len(errors)<1.5,('changed neighboring shot',frame_no))
    base.check(max(retake_error)<2.0,('alternate source frame',max(retake_error)))
    audio_alt,sound_rows=invoke('soundalt',source='SoundRetake')
    base.check(base.timing(audio_alt,75,29)==(w,h),'sound-only retake timing')
    base.check(sound_rows[:-1] == rows[:-1],'sound-only retake changed the picture edit list')
    base.check(base.hashes(audio_alt)==base.hashes(movie),'sound-only retake changed a decoded video frame')
    sound_frames=len(mix)//2
    with wave.open(str(root/'SoundRetake.wav'),'rb') as sf:
        sound_pcm=array.array('h',sf.readframes(sound_frames))
        if sys.byteorder != 'little': sound_pcm.byteswap()
    oracle=[0]*(sound_frames*2)
    for left,dur,offset,gain,lead,tail,fi,fo,ch,tone in [
        (0,22,17,.65,0,4,3,7,1,880),(22,19,11,.42,3,5,7,5,1,880),(59,16,34,.75,2,0,3,2,0,440)]:
        lo,hi=f(left-lead),f(left+dur+tail)
        attack,release=f(left-lead+fi),f(left+dur+tail-fo)
        translate=f(abs(offset-left))*(1 if offset>=left else -1)
        for sample in range(lo,hi):
            amp=min(1,(sample-lo)/(attack-lo-1),(hi-sample-1)/(hi-release-1))
            oracle[2*sample+ch]+=base.sine(sample+translate,tone)*gain*amp
    pcm_peak=max(abs(max(-32768,min(32767,int(math.copysign(math.floor(abs(a)+.5),a))))-b) for a,b in zip(oracle,sound_pcm))
    base.check(pcm_peak <= 1,('sound-only sample/lead/tail/fade error',pcm_peak))
    sound_encoded=base.pcm(audio_alt,sound_frames)
    sound_corr=[base.correlation(sound_encoded[i::2],sound_pcm[i::2]) for i in [0,1]]
    base.check(min(sound_corr)>.995,('sound-only decoded AAC mismatch',sound_corr))
    base.check(base.rms(sound_encoded[2*f(6):2*f(12):2])<8 and
               base.rms(sound_encoded[2*f(6)+1:2*f(12):2])>100,'candidate routing was not applied')
    old_roll,_=invoke('roll_before',source='PreRoll')
    rolled,roll_rows=invoke('roll_after',source='Roll')
    base.check([x['frame'] for x in roll_rows[:-1]] == [0,22,31,45,59],'non-ripple cut positions')
    base.check([x['source'] for x in roll_rows[:-1]] == [0,2,0,1,0],'anchored picture takes')
    base.check([x['sourceFrame'] for x in roll_rows[:-1]] == [4,11,38,12,34],'rolled picture source clocks')
    base.check(base.timing(rolled,75,29)==base.timing(old_roll,75,29)==(w,h),'rolled master duration and format')
    raw0=base.decode(old_roll,'-map','0:v:0','-pix_fmt','rgb24','-fps_mode','passthrough','-f','rawvideo')
    raw1=base.decode(rolled,'-map','0:v:0','-pix_fmt','rgb24','-fps_mode','passthrough','-f','rawvideo')
    roll_error=[]
    # Independent expected asset and frame in all five windows.
    for j,(source,local) in enumerate([(source,k) for source,lo,n in [(0,4,22),(2,11,9),(0,38,14),(1,12,14),(0,34,16)]
                                       for k in range(lo,lo+n)]):
        at=j*w*h*3
        rgb=raw1[at:at+3]
        base.check(rgb[source]>max(rgb[(source+1)%3],rgb[(source+2)%3])+45,('roll source',j))
        row=raw1[at+(h//2)*w*3:at+(h//2+1)*w*3]
        white=[x for x in range(w) if min(row[x*3:x*3+3])>210]
        base.check(len(white)>6,('roll frame stamp',j))
        roll_error.append(abs(sum(white)/len(white)+.5-(20+(w-40)*local/63)))
        aa,bb=raw0[at:at+w*h*3],raw1[at:at+w*h*3]
        delta_picture=sum(abs(x-y) for x,y in zip(aa,bb))/len(aa)
        base.check(delta_picture<1.5 if not 41<=j<45 else delta_picture>20,('roll changed picture neighborhood',j))
    base.check(max(roll_error)<2.0,('roll source phase',max(roll_error)))
    roll_pcm=array.array('h')
    with wave.open(str(root/'Roll.wav'),'rb') as data:
        roll_pcm.frombytes(data.readframes(len(mix)//2))
    if sys.byteorder != 'little': roll_pcm.byteswap()
    oracle_roll=[0]*len(roll_pcm)
    for dest,count,src,gain,j,l,fi,fo,ch,tone in [
        (0,22,4,.65,0,4,3,7,0,440),(22,9,11,.42,3,0,7,0,1,880),
        (31,14,20,.42,0,5,0,5,1,880),(45,14,42,.50,2,3,2,3,0,440),(59,16,34,.75,2,0,3,2,0,440)]:
        lo,hi=f(dest-j),f(dest+count+l)
        attack,release=f(dest-j+fi),f(dest+count+l-fo)
        shift=f(abs(src-dest))*(1 if src>=dest else -1)
        for sample in range(lo,hi):
            envelope=min(1,(sample-lo)/(attack-lo-1) if fi else 1,
                         (hi-sample-1)/(hi-release-1) if fo else 1)
            oracle_roll[sample*2+ch]+=base.sine(sample+shift,tone)*gain*envelope
    peak=max(abs(max(-32768,min(32767,int(math.copysign(math.floor(abs(a)+.5),a))))-b) for a,b in zip(oracle_roll,roll_pcm))
    base.check(peak<=1,('roll J/L/phase oracle',peak))
    roll_snd=base.pcm(rolled,len(roll_pcm)//2)
    roll_corr=[base.correlation(roll_snd[i::2],roll_pcm[i::2]) for i in [0,1]]
    base.check(min(roll_corr)>.995,('roll decoded AAC',roll_corr))
    slide,slide_rows=invoke('slide',source='Slide')
    base.check([x['frame'] for x in slide_rows[:-1]] == [0,22,35,45,59],'slide both boundaries and no ripple')
    base.check([x['source'] for x in slide_rows[:-1]] == [0,2,0,1,0],'slide source identity')
    base.check([x['sourceFrame'] for x in slide_rows[:-1]] == [4,11,38,12,34],'slide source phase')
    base.check(base.timing(slide,75,29)==(w,h),'slide format and total length')
    art=base.decode(slide,'-map','0:v:0','-pix_fmt','rgb24','-fps_mode','passthrough','-f','rawvideo')
    slide_errors=[]
    for j,(source,local) in enumerate([(source,k) for source,lo,n in [(0,4,22),(2,11,13),(0,38,10),(1,12,14),(0,34,16)]
                                       for k in range(lo,lo+n)]):
        at=j*w*h*3
        rgb=art[at:at+3]
        base.check(rgb[source]>max(rgb[(source+1)%3],rgb[(source+2)%3])+45,('slide source',j))
        row=art[at+(h//2)*w*3:at+(h//2+1)*w*3]
        stamp=[x for x in range(w) if min(row[x*3:x*3+3])>210]
        base.check(len(stamp)>6,('slide decoded stamp',j))
        slide_errors.append(abs(sum(stamp)/len(stamp)+.5-(20+(w-40)*local/63)))
    base.check(max(slide_errors)<2.0,('slide source phase',max(slide_errors)))
    slide_pcm=array.array('h')
    with wave.open(str(root/'Slide.wav'),'rb') as snd:
        slide_pcm.frombytes(snd.readframes(len(mix)//2))
    if sys.byteorder != 'little': slide_pcm.byteswap()
    slide_oracle=[0]*len(slide_pcm)
    for out,count,src,gain,j,l,fi,fo,ch,tone in [
        (0,22,4,.65,0,4,3,7,0,440),(22,13,11,.42,3,0,7,0,1,880),
        (35,10,37,.42,0,5,0,5,0,440),(45,14,42,.50,2,3,2,3,0,440),(59,16,34,.75,2,0,3,2,0,440)]:
        lo,hi=f(out-j),f(out+count+l)
        attack,release=f(out-j+fi),f(out+count+l-fo)
        shift=f(abs(src-out))*(1 if src>=out else -1)
        for sample in range(lo,hi):
            weight=min(1,(sample-lo)/(attack-lo-1) if fi else 1,(hi-sample-1)/(hi-release-1) if fo else 1)
            slide_oracle[sample*2+ch]+=base.sine(sample+shift,tone)*gain*weight
    def sample16(x): return max(-32768,min(32767,int(math.copysign(math.floor(abs(x)+.5),x))))
    slide_peak=max(abs(sample16(a)-b) for a,b in zip(slide_oracle,slide_pcm))
    base.check(slide_peak<=1,('slide independent J/L and A/V phase',slide_peak))
    slide_audio=base.pcm(slide,len(slide_pcm)//2)
    slide_corr=[base.correlation(slide_audio[i::2],slide_pcm[i::2]) for i in [0,1]]
    base.check(min(slide_corr)>.995,('slide AAC after new placement',slide_corr))
    slip,slip_rows=invoke('slip',source='Slip')
    base.check([x['frame'] for x in slip_rows[:-1]] == [0,22,31,41,59],'slip fixed boundaries')
    base.check([x['source'] for x in slip_rows[:-1]] == [0,2,0,1,0],'slip source identity')
    base.check([x['sourceFrame'] for x in slip_rows[:-1]] == [4,11,42,8,34],'slip source phase')
    base.check(base.timing(slip,75,29)==(w,h),'slip format and total length')
    art=base.decode(slip,'-map','0:v:0','-pix_fmt','rgb24','-fps_mode','passthrough','-f','rawvideo')
    slip_errors=[]
    for j,(source,local) in enumerate([(source,k) for source,lo,n in [(0,4,22),(2,11,9),(0,42,10),(1,8,18),(0,34,16)]
                                       for k in range(lo,lo+n)]):
        at=j*w*h*3
        rgb=art[at:at+3]
        base.check(rgb[source]>max(rgb[(source+1)%3],rgb[(source+2)%3])+45,('slip source',j))
        row=art[at+(h//2)*w*3:at+(h//2+1)*w*3]
        stamp=[x for x in range(w) if min(row[x*3:x*3+3])>210]
        base.check(len(stamp)>6,('slip decoded stamp',j))
        slip_errors.append(abs(sum(stamp)/len(stamp)+.5-(20+(w-40)*local/63)))
    base.check(max(slip_errors)<2.0,('slip source phase',max(slip_errors)))
    slip_pcm=array.array('h')
    with wave.open(str(root/'Slip.wav'),'rb') as snd:
        slip_pcm.frombytes(snd.readframes(len(mix)//2))
    if sys.byteorder != 'little': slip_pcm.byteswap()
    base.check(len(slip_pcm)==len(mix),'slip PCM length')
    slip_oracle=[0]*len(slip_pcm)
    for out,count,src,gain,j,l,fi,fo,ch,tone in [
        (0,22,4,.65,0,4,3,7,0,440),(22,9,11,.42,3,0,7,0,1,880),
        (31,10,41,.42,2,5,2,5,0,440),(59,16,34,.75,2,0,3,2,0,440)]:
        lo,hi=f(out-j),f(out+count+l)
        attack,release=f(out-j+fi),f(out+count+l-fo)
        shift=f(abs(src-out))*(1 if src>=out else -1)
        for sample in range(lo,hi):
            weight=min(1,(sample-lo)/(attack-lo-1) if fi else 1,(hi-sample-1)/(hi-release-1) if fo else 1)
            slip_oracle[sample*2+ch]+=base.sine(sample+shift,tone)*gain*weight
    slip_peak=max(abs(sample16(a)-b) for a,b in zip(slip_oracle,slip_pcm))
    base.check(slip_peak<=1,('slip independent J/L and A/V phase',slip_peak))
    slip_audio=base.pcm(slip,len(slip_pcm)//2)
    slip_corr=[base.correlation(slip_audio[i::2],slip_pcm[i::2]) for i in [0,1]]
    base.check(min(slip_corr)>.995,('slip AAC after linked source change',slip_corr))
    extract,extract_rows=invoke('extract',source='Extract')
    base.check([x['frame'] for x in extract_rows[:-1]] == [0,22,31,36,43],'extract compacted boundaries')
    base.check([x['source'] for x in extract_rows[:-1]] == [0,2,2,1,0],'extract source identity')
    base.check([x['sourceFrame'] for x in extract_rows[:-1]] == [4,11,20,19,34],'extract source phase')
    base.check(base.timing(extract,59,29)==(w,h),'extract format and compact duration')
    art=base.decode(extract,'-map','0:v:0','-pix_fmt','rgb24','-fps_mode','passthrough','-f','rawvideo')
    extract_errors=[]
    for j,(source,local) in enumerate([(source,k) for source,lo,n in [(0,4,22),(2,11,9),(2,20,5),(1,19,7),(0,34,16)]
                                       for k in range(lo,lo+n)]):
        at=j*w*h*3
        rgb=art[at:at+3]
        base.check(rgb[source]>max(rgb[(source+1)%3],rgb[(source+2)%3])+45,('extract source',j))
        row=art[at+(h//2)*w*3:at+(h//2+1)*w*3]
        stamp=[x for x in range(w) if min(row[x*3:x*3+3])>210]
        base.check(len(stamp)>6,('extract decoded stamp',j))
        extract_errors.append(abs(sum(stamp)/len(stamp)+.5-(20+(w-40)*local/63)))
    base.check(max(extract_errors)<2.0,('extract source phase',max(extract_errors)))
    extract_pcm=array.array('h')
    with wave.open(str(root/'Extract.wav'),'rb') as snd:
        extract_pcm.frombytes(snd.readframes(f(59)))
    if sys.byteorder != 'little': extract_pcm.byteswap()
    base.check(len(extract_pcm)==f(59)*2,'extract PCM length')
    extract_oracle=[0]*len(extract_pcm)
    for out,count,src,gain,j,l,fi,fo,ch,tone in [
        (0,22,4,.65,0,4,3,7,0,440),(22,9,11,.42,3,0,7,0,1,880),
        (31,5,20,.42,0,0,0,0,1,880),(43,16,34,.75,2,0,3,2,0,440)]:
        lo,hi=f(out-j),f(out+count+l)
        attack,release=f(out-j+fi),f(out+count+l-fo)
        shift=f(abs(src-out))*(1 if src>=out else -1)
        for sample in range(lo,hi):
            weight=min(1,(sample-lo)/(attack-lo-1) if fi else 1,(hi-sample-1)/(hi-release-1) if fo else 1)
            extract_oracle[sample*2+ch]+=base.sine(sample+shift,tone)*gain*weight
    extract_peak=max(abs(sample16(a)-b) for a,b in zip(extract_oracle,extract_pcm))
    base.check(extract_peak<=1,('extract independent J/L and A/V phase',extract_peak))
    extract_audio=base.pcm(extract,len(extract_pcm)//2)
    extract_corr=[base.correlation(extract_audio[i::2],extract_pcm[i::2]) for i in [0,1]]
    base.check(min(extract_corr)>.995,('extract AAC after removing marked range',extract_corr))
    overwrite,overwrite_rows=invoke('overwrite',source='Overwrite')
    base.check([x['frame'] for x in overwrite_rows[:-1]] == [0,22,31,36,52,59],'overwrite fixed outer timing with overwrite cut')
    base.check([x['source'] for x in overwrite_rows[:-1]] == [0,2,2,2,1,0],'overwrite source identity')
    base.check([x['sourceFrame'] for x in overwrite_rows[:-1]] == [4,11,20,44,19,34],'overwrite source phase')
    base.check(base.timing(overwrite,75,29)==(w,h),'overwrite format and same duration')
    art=base.decode(overwrite,'-map','0:v:0','-pix_fmt','rgb24','-fps_mode','passthrough','-f','rawvideo')
    overwrite_errors=[]
    for j,(source,local) in enumerate([(source,k) for source,lo,n in [(0,4,22),(2,11,9),(2,20,5),(2,44,16),(1,19,7),(0,34,16)]
                                       for k in range(lo,lo+n)]):
        at=j*w*h*3
        rgb=art[at:at+3]
        base.check(rgb[source]>max(rgb[(source+1)%3],rgb[(source+2)%3])+45,('overwrite source',j))
        row=art[at+(h//2)*w*3:at+(h//2+1)*w*3]
        stamp=[x for x in range(w) if min(row[x*3:x*3+3])>210]
        base.check(len(stamp)>6,('overwrite decoded stamp',j))
        overwrite_errors.append(abs(sum(stamp)/len(stamp)+.5-(20+(w-40)*local/63)))
    base.check(max(overwrite_errors)<2.0,('overwrite source phase',max(overwrite_errors)))
    overwrite_pcm=array.array('h')
    with wave.open(str(root/'Overwrite.wav'),'rb') as snd:
        overwrite_pcm.frombytes(snd.readframes(f(75)))
    if sys.byteorder != 'little': overwrite_pcm.byteswap()
    base.check(len(overwrite_pcm)==f(75)*2,'overwrite PCM length')
    overwrite_oracle=[0]*len(overwrite_pcm)
    for out,count,src,gain,j,l,fi,fo,ch,tone in [
        (0,22,4,.65,0,4,3,7,0,440),(22,9,11,.42,3,0,7,0,1,880),
        (31,5,20,.42,0,0,0,0,1,880),(36,16,44,1,0,0,0,0,1,880),(59,16,34,.75,2,0,3,2,0,440)]:
        lo,hi=f(out-j),f(out+count+l)
        attack,release=f(out-j+fi),f(out+count+l-fo)
        shift=f(abs(src-out))*(1 if src>=out else -1)
        for sample in range(lo,hi):
            weight=min(1,(sample-lo)/(attack-lo-1) if fi else 1,(hi-sample-1)/(hi-release-1) if fo else 1)
            overwrite_oracle[sample*2+ch]+=base.sine(sample+shift,tone)*gain*weight
    overwrite_peak=max(abs(sample16(a)-b) for a,b in zip(overwrite_oracle,overwrite_pcm))
    base.check(overwrite_peak<=1,('overwrite independent J/L and A/V phase',overwrite_peak))
    overwrite_audio=base.pcm(overwrite,len(overwrite_pcm)//2)
    overwrite_corr=[base.correlation(overwrite_audio[i::2],overwrite_pcm[i::2]) for i in [0,1]]
    base.check(min(overwrite_corr)>.995,('overwrite AAC after replacing marked range',overwrite_corr))
    relocate,relocate_rows=invoke('relocate',source='Relocate')
    base.check([x['frame'] for x in relocate_rows[:-1]] == [0,22,31,36,43,59,64],'relocate moved range and retained segments')
    base.check([x['source'] for x in relocate_rows[:-1]] == [0,2,2,1,0,2,1],'relocate source identity')
    base.check([x['sourceFrame'] for x in relocate_rows[:-1]] == [4,11,20,19,34,25,8],'relocate source phase')
    base.check(base.timing(relocate,75,29)==(w,h),'relocate format and same duration')
    art=base.decode(relocate,'-map','0:v:0','-pix_fmt','rgb24','-fps_mode','passthrough','-f','rawvideo')
    relocate_errors=[]
    for j,(source,local) in enumerate([(source,k) for source,lo,n in [(0,4,22),(2,11,9),(2,20,5),(1,19,7),(0,34,16),(2,25,5),(1,8,11)]
                                       for k in range(lo,lo+n)]):
        at=j*w*h*3
        rgb=art[at:at+3]
        base.check(rgb[source]>max(rgb[(source+1)%3],rgb[(source+2)%3])+45,('relocate source',j))
        row=art[at+(h//2)*w*3:at+(h//2+1)*w*3]
        stamp=[x for x in range(w) if min(row[x*3:x*3+3])>210]
        base.check(len(stamp)>6,('relocate decoded stamp',j))
        relocate_errors.append(abs(sum(stamp)/len(stamp)+.5-(20+(w-40)*local/63)))
    base.check(max(relocate_errors)<2.0,('relocate source phase',max(relocate_errors)))
    relocate_pcm=array.array('h')
    with wave.open(str(root/'Relocate.wav'),'rb') as snd:
        relocate_pcm.frombytes(snd.readframes(f(75)))
    if sys.byteorder != 'little': relocate_pcm.byteswap()
    base.check(len(relocate_pcm)==f(75)*2,'relocate PCM length')
    relocate_oracle=[0]*len(relocate_pcm)
    for out,count,src,gain,j,l,fi,fo,ch,tone in [
        (0,22,4,.65,0,4,3,7,0,440),(22,9,11,.42,3,0,7,0,1,880),
        (31,5,20,.42,0,0,0,0,1,880),(43,16,34,.75,2,0,3,2,0,440),(59,5,25,.42,0,5,0,5,1,880)]:
        lo,hi=f(out-j),f(out+count+l)
        attack,release=f(out-j+fi),f(out+count+l-fo)
        shift=f(abs(src-out))*(1 if src>=out else -1)
        for sample in range(lo,hi):
            weight=min(1,(sample-lo)/(attack-lo-1) if fi else 1,(hi-sample-1)/(hi-release-1) if fo else 1)
            relocate_oracle[sample*2+ch]+=base.sine(sample+shift,tone)*gain*weight
    relocate_peak=max(abs(sample16(a)-b) for a,b in zip(relocate_oracle,relocate_pcm))
    base.check(relocate_peak<=1,('relocate independent J/L and A/V phase',relocate_peak))
    relocate_audio=base.pcm(relocate,len(relocate_pcm)//2)
    relocate_corr=[base.correlation(relocate_audio[i::2],relocate_pcm[i::2]) for i in [0,1]]
    base.check(min(relocate_corr)>.995,('relocate AAC after transplanting marked range',relocate_corr))
    insert_span,insert_span_rows=invoke('insert_span',source='InsertSpan')
    base.check([x['frame'] for x in insert_span_rows[:-1]] == [0,22,31,36,52,57,75],'insert_span inserted take preserves all original frames')
    base.check([x['source'] for x in insert_span_rows[:-1]] == [0,2,2,2,2,1,0],'insert_span source identity')
    base.check([x['sourceFrame'] for x in insert_span_rows[:-1]] == [4,11,20,44,25,8,34],'insert_span source phase')
    base.check(base.timing(insert_span,91,29)==(w,h),'insert_span format and new duration')
    art=base.decode(insert_span,'-map','0:v:0','-pix_fmt','rgb24','-fps_mode','passthrough','-f','rawvideo')
    insert_span_errors=[]
    for j,(source,local) in enumerate([(source,k) for source,lo,n in [(0,4,22),(2,11,9),(2,20,5),(2,44,16),(2,25,5),(1,8,18),(0,34,16)]
                                       for k in range(lo,lo+n)]):
        at=j*w*h*3
        rgb=art[at:at+3]
        base.check(rgb[source]>max(rgb[(source+1)%3],rgb[(source+2)%3])+45,('insert_span source',j))
        row=art[at+(h//2)*w*3:at+(h//2+1)*w*3]
        stamp=[x for x in range(w) if min(row[x*3:x*3+3])>210]
        base.check(len(stamp)>6,('insert_span decoded stamp',j))
        insert_span_errors.append(abs(sum(stamp)/len(stamp)+.5-(20+(w-40)*local/63)))
    base.check(max(insert_span_errors)<2.0,('insert_span source phase',max(insert_span_errors)))
    insert_span_pcm=array.array('h')
    with wave.open(str(root/'InsertSpan.wav'),'rb') as snd:
        insert_span_pcm.frombytes(snd.readframes(f(91)))
    if sys.byteorder != 'little': insert_span_pcm.byteswap()
    base.check(len(insert_span_pcm)==f(91)*2,'insert_span PCM length')
    insert_span_oracle=[0]*len(insert_span_pcm)
    for out,count,src,gain,j,l,fi,fo,ch,tone in [
        (0,22,4,.65,0,4,3,7,0,440),(22,9,11,.42,3,0,7,0,1,880),
        (31,5,20,.42,0,0,0,0,1,880),(36,16,44,1,0,0,0,0,1,880),(52,5,25,.42,0,5,0,5,1,880),(75,16,34,.75,2,0,3,2,0,440)]:
        lo,hi=f(out-j),f(out+count+l)
        attack,release=f(out-j+fi),f(out+count+l-fo)
        shift=f(abs(src-out))*(1 if src>=out else -1)
        for sample in range(lo,hi):
            weight=min(1,(sample-lo)/(attack-lo-1) if fi else 1,(hi-sample-1)/(hi-release-1) if fo else 1)
            insert_span_oracle[sample*2+ch]+=base.sine(sample+shift,tone)*gain*weight
    insert_span_peak=max(abs(sample16(a)-b) for a,b in zip(insert_span_oracle,insert_span_pcm))
    base.check(insert_span_peak<=1,('insert_span independent J/L and A/V phase',insert_span_peak))
    insert_span_audio=base.pcm(insert_span,len(insert_span_pcm)//2)
    insert_span_corr=[base.correlation(insert_span_audio[i::2],insert_span_pcm[i::2]) for i in [0,1]]
    base.check(min(insert_span_corr)>.995,('insert_span AAC after inserting staged range',insert_span_corr))
    lift,lift_rows=invoke('lift',source='Lift')
    base.check([x['frame'] for x in lift_rows[:-1]] == [0,22,31,36,52,59],'lift fixed master addresses')
    base.check([x['source'] for x in lift_rows[:-1]] == [0,2,2,3,1,0],'lift only authored black candidate')
    base.check([x['sourceFrame'] for x in lift_rows[:-1]] == [4,11,20,0,19,34],'lift source phase')
    base.check(base.timing(lift,75,29)==(w,h),'lift preserves total duration')
    decoded_lift=base.decode(lift,'-map','0:v:0','-pix_fmt','rgb24','-fps_mode','passthrough','-f','rawvideo')
    lift_errors=[]
    black_peak=0
    for j,(source,local) in enumerate([(src,k) for src,lo,n in [(0,4,22),(2,11,9),(2,20,5),(3,0,16),(1,19,7),(0,34,16)]
                                       for k in range(lo,lo+n)]):
        at=j*w*h*3
        if source==3:
            black_peak=max(black_peak,max(decoded_lift[at:at+w*h*3]))
            continue
        rgb=decoded_lift[at:at+3]
        base.check(rgb[source]>max(rgb[(source+1)%3],rgb[(source+2)%3])+45,('unchanged lift neighbor source',j))
        row=decoded_lift[at+(h//2)*w*3:at+(h//2+1)*w*3]
        stamp=[x for x in range(w) if min(row[x*3:x*3+3])>210]
        base.check(len(stamp)>6,('lift neighbor stamp',j))
        lift_errors.append(abs(sum(stamp)/len(stamp)+.5-(20+(w-40)*local/63)))
    base.check(black_peak<=2 and max(lift_errors)<2.0,('lift black/unchanged source phase',black_peak,max(lift_errors)))
    lift_pcm=array.array('h')
    with wave.open(str(root/'Lift.wav'),'rb') as snd:
        lift_pcm.frombytes(snd.readframes(f(75)))
    if sys.byteorder != 'little': lift_pcm.byteswap()
    lo,hi=f(36),f(52)
    base.check(len(lift_pcm)==len(mix) and lift_pcm[:2*lo]==mix[:2*lo] and lift_pcm[2*hi:]==mix[2*hi:]
                and not any(lift_pcm[2*lo:2*hi]),'lift only mutes the exact PCM interval')
    lifted_aac=base.pcm(lift,f(75))
    lift_corr=[base.correlation(lifted_aac[i::2],lift_pcm[i::2]) for i in [0,1]]
    base.check(min(lift_corr)>.995,'lift decoded AAC correctness')
    gap_silence=base.rms(lifted_aac[2*(lo+1024):2*(hi-1024)])
    base.check(gap_silence<2,('lift decoded audio interior not silent',gap_silence))
    pair,pair_rows=invoke('lift_pair',source='LiftPair')
    pair_ranges=(range(7,13),range(36,52))
    pair_frames=set().union(*(set(r) for r in pair_ranges))
    base.check(base.timing(pair,75,29)==(w,h),'paired lift preserves duration')
    base.check([x['frame'] for x in pair_rows[:-1]] == [0,7,13,22,31,36,52,59] and
               [x['source'] for x in pair_rows[:-1]] == [0,3,0,2,2,3,1,0] and
               [x['sourceFrame'] for x in pair_rows[:-1]] == [4,0,17,11,20,0,19,34],'paired lift fixed EDL')
    pair_pixels=base.decode(pair,'-map','0:v:0','-pix_fmt','rgb24','-fps_mode','passthrough','-f','rawvideo')
    pair_errors=[]
    pair_peak=0
    initial=[(src,k) for src,start,n in [(0,4,22),(2,11,9),(2,20,10),(1,8,18),(0,34,16)]
             for k in range(start,start+n)]
    for j,(source,local) in enumerate(initial):
        at=j*w*h*3
        if j in pair_frames:
            pair_peak=max(pair_peak,max(pair_pixels[at:at+w*h*3]))
            continue
        rgb=pair_pixels[at:at+3]
        base.check(rgb[source]>max(rgb[(source+1)%3],rgb[(source+2)%3])+45,('pair preserved source',j))
        row=pair_pixels[at+(h//2)*w*3:at+(h//2+1)*w*3]
        stamp=[x for x in range(w) if min(row[x*3:x*3+3])>210]
        base.check(len(stamp)>6,('pair preserved source position',j))
        pair_errors.append(abs(sum(stamp)/len(stamp)+.5-(20+(w-40)*local/63)))
    base.check(pair_peak<=2 and max(pair_errors)<2,('both gaps black; outside phases',pair_peak,max(pair_errors)))
    pair_pcm=array.array('h')
    with wave.open(str(root/'LiftPair.wav'),'rb') as snd:
        pair_pcm.frombytes(snd.readframes(f(75)))
    if sys.byteorder != 'little': pair_pcm.byteswap()
    pair_audio=base.pcm(pair,f(75))
    pair_corr=[base.correlation(pair_audio[i::2],pair_pcm[i::2]) for i in [0,1]]
    pair_gap_samples=0
    pair_gap_rms=[]
    past=0
    base.check(len(pair_pcm)==len(mix),'paired lift exact stereo extent')
    for r in pair_ranges:
        q,sample_end=f(r.start),f(r.stop)
        base.check(pair_pcm[2*past:2*q]==mix[2*past:2*q],'preserved between disjoint gaps')
        base.check(not any(pair_pcm[2*q:2*sample_end]),'exact silence in both PCM gaps')
        pair_gap_samples+=sample_end-q
        pair_gap_rms.append(base.rms(pair_audio[2*(q+1024):2*(sample_end-1024)]))
        past=sample_end
    base.check(pair_pcm[2*past:]==mix[2*past:] and min(pair_corr)>.995 and max(pair_gap_rms)<2,
               ('paired lift actual AAC silence and protected tail',pair_corr,pair_gap_rms))
    mute,_=invoke('mute',options=['--mute','--half'])
    base.check(base.timing(mute,75,29)==(w//2,h//2) and len(base.stream(mute))==1,'mute/half')
    invoke('broken',source='BadMaster',ok=False)
    invoke('badflags',options=['--clips'],ok=False)
    invoke('badresume',options=['--resume'],ok=False)
    invoke('missing',source='shot-0',ok=False)
    base.check(base.sha(root/'Master.animuse-pack')==before,'source changed')
    result=dict(fps=29,frames=frame,pictureSize=[w,h],cutFrames=[0,22,31,41,59],
                sourceStartFrames=[4,11,20,8,34],maxMarkerErrorPx=round(max(position),4),
                stereoFrames=len(mix)//2,maxPCMSampleDelta=delta,AACCorrelation=[round(x,6) for x in corr],
                splitPictureEqual=75,splitSamplesEqual=len(mix)//2,retakePictureFrames=22,
                retakeUnchangedNeighborFrames=53,retakeAudioSamplesEqual=len(mix)//2,
                retakeMarkerErrorPx=round(max(retake_error),4),soundRetakeDecodedFramesEqual=75,
                soundRetakePCMSamples=sound_frames,soundRetakeMaxPCMDelta=pcm_peak,
                soundRetakeAACCorrelation=[round(x,6) for x in sound_corr],
                rollBoundaryBefore=41,rollBoundaryAfter=45,rollEditedFrames=4,rollUnaffectedFrames=71,
                rollMarkerErrorPx=round(max(roll_error),4),rollPCMMaxDelta=peak,
                rollAACCorrelation=[round(x,6) for x in roll_corr],slideCutFrames=[0,22,35,45,59],
                slideCenterFrames=10,slideMarkerErrorPx=round(max(slide_errors),4),slidePCMMaxDelta=slide_peak,
                slideAACCorrelation=[round(x,6) for x in slide_corr],slipCutFrames=[0,22,31,41,59],
                slipMarkerErrorPx=round(max(slip_errors),4),slipPCMMaxDelta=slip_peak,
                slipAACCorrelation=[round(x,6) for x in slip_corr],extractCutFrames=[0,22,31,36,43],
                extractFrames=59,extractMarkerErrorPx=round(max(extract_errors),4),extractPCMMaxDelta=extract_peak,
                extractAACCorrelation=[round(x,6) for x in extract_corr],overwriteCutFrames=[0,22,31,36,52,59],
                overwriteFrames=75,overwriteMarkerErrorPx=round(max(overwrite_errors),4),overwritePCMMaxDelta=overwrite_peak,
                overwriteAACCorrelation=[round(x,6) for x in overwrite_corr],relocateCutFrames=[0,22,31,36,43,59,64],
                relocateFrames=75,relocateMarkerErrorPx=round(max(relocate_errors),4),relocatePCMMaxDelta=relocate_peak,
                relocateAACCorrelation=[round(x,6) for x in relocate_corr],insertSpanCutFrames=[0,22,31,36,52,57,75],
                insertSpanFrames=91,insertSpanMarkerErrorPx=round(max(insert_span_errors),4),insertSpanPCMMaxDelta=insert_span_peak,
                insertSpanAACCorrelation=[round(x,6) for x in insert_span_corr],liftFrames=75,liftBlackFrames=16,
                liftBlackPeak=black_peak,liftMarkerErrorPx=round(max(lift_errors),4),
                liftSilentPCMFrames=hi-lo,liftAACGapRMS=round(gap_silence,4),
                liftAACCorrelation=[round(x,6) for x in lift_corr],pairBlackFrames=len(pair_frames),pairBlackPeak=pair_peak,
                pairUntouchedFrames=len(pair_errors),pairMarkerErrorPx=round(max(pair_errors),4),
                pairSilentPCM=pair_gap_samples,pairUntouchedPCM=f(75)-pair_gap_samples,
                pairAACCorrelation=[round(x,6) for x in pair_corr],pairAACSilenceRMS=[round(x,4) for x in pair_gap_rms],
                legacyZipExactBytes=legacy_zip_bytes,videoSHA256=base.sha(movie),
                sourceSHA256=before,engine="Swift editor commands + animuse-reel --master / Cairo / FFmpeg, not iOS")
    (root/'Master-proof.json').write_text(json.dumps(result,indent=2,sort_keys=True)+'\n')
    print("PASS",json.dumps(result,sort_keys=True))
if __name__=="__main__":
    if sys.argv[1]=="make": make(Path(sys.argv[2]))
    else: prove(Path(sys.argv[1]),Path(sys.argv[2]))
