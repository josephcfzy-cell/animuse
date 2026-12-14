"""Independent decoder for the Swift CLI + actual app controller output."""
import hashlib, io, json, math, pathlib, signal, subprocess, sys, time, zipfile
from PIL import Image, ImageChops
root, cli = (pathlib.Path(x).resolve() for x in sys.argv[1:])
calibration, day = root / 'calibration.animuse', root / 'Daybreak.animuse'
seen = 0

def invoke(source,name,*args,fail=False):
    dst = root / name
    result = subprocess.run([str(cli), str(source), str(dst), *args], capture_output=True)
    if fail:
        assert result.returncode != 0, name
    else:
        assert result.returncode == 0, str(result.stderr)
        receipt=json.loads(result.stdout)
        assert receipt['output']==name and dst.stat().st_size>0
    return dst

def package(file):
    global seen
    with zipfile.ZipFile(file) as z:
        assert z.testzip() is None
        meta = json.loads(z.read('stereo.json'))
        entries = {}
        for key in z.namelist():
            if key.endswith('.tiff'):
                img = Image.open(io.BytesIO(z.read(key)))
                assert img.format=='TIFF' and img.size==(meta['width'],meta['height']) and img.mode == 'RGBA'
                img.load()
                entries[key]=img
                seen+=1
        assert len(entries)==meta['images']
        return meta,entries

def centroid(image,y,start=0):
    row=[image.getpixel((x,y))[3] for x in range(start,image.width)]
    weight=sum(row)
    assert weight>1000
    return sum((i+start+0.5)*w for i,w in enumerate(row))/weight

def same(a,b):
    assert a.size==b.size and a.tobytes()==b.tobytes()

def movie(file,frames,w,h,rate,layout,sar='1:1'):
    details=json.loads(subprocess.check_output(['ffprobe','-loglevel','error','-show_streams','-count_frames',
                                                 '-of','json',str(file)]))['streams']
    assert len(details)==1
    info=details[0]
    assert info['codec_name']=='mjpeg' and int(info['nb_read_frames'])==frames and info['r_frame_rate']==rate
    assert (info['width'],info['height'])==(w,h)
    assert info['sample_aspect_ratio']==sar, info
    assert int(info['duration_ts'])*evalrate(info['time_base'])==round(frames/evalrate(rate),10) or abs(float(info['duration'])-frames/evalrate(rate))<1e-5
    tags = [s['type'] for s in info.get('side_data_list',[]) if s['side_data_type']=='Stereo 3D']
    assert tags==([layout] if layout else []),tags
    pixels=subprocess.check_output(['ffmpeg','-loglevel','error','-threads','1','-i',str(file),'-pix_fmt','rgb24',
                                    '-f','rawvideo','-threads','1','-'])
    assert len(pixels)==frames*w*h*3
    return [Image.frombytes('RGB',(w,h),pixels[i:i+w*h*3]) for i in range(0,len(pixels),w*h*3)]

def evalrate(s):
    a,b=map(int,s.split('/'))
    return a / b

m,eyes=package(root/'controller.zip')
assert m['channels'] and m['fps']==[24,1] and m['images']==30
expected=[320*math.sqrt(3)/2*0.24*(1/z-.1) for z in (4,10,25,4)]
maxerr=0; samples=[]
for f in range(1,4):
    frame='frame_%08d.tiff'%f
    l,r=[eyes[eye+'/'+frame] for eye in ['left','right']]
    for eye,img in [('left',l),('right',r)]:
        assert img.getpixel((84,154))[3]==128
        for channel in 'RGBA':
            grey=eyes[eye+'/'+channel+'/'+frame]
            assert grey.getchannel('A').getextrema()==(255,255)
            for colour in 'RGB': same(grey.getchannel(colour),img.getchannel(channel))
    measured=[]
    for y,begin in [(36,0),(77,0),(118,0),(154,140)]:
        measured.append(centroid(l,y,begin)-centroid(r,y,begin))
    samples.append(measured)
    maxerr=max(maxerr,*(abs(x-y) for x,y in zip(measured,expected)))
    assert maxerr<.04,(expected,measured)
    assert abs((centroid(l,36)+centroid(r,36))/2 - (75+60*f/24))<.02

for layout in ['pair','sideBySide','topBottom','anaglyph']:
    out=invoke(calibration,layout+'.zip','--range','1:3','--layout',layout)
    meta,images=package(out)
    assert meta['layout']==layout
    for f in range(1,4):
        key='frame_%08d.tiff'%f
        l,r=eyes['left/'+key],eyes['right/'+key]
        if layout=='pair':
            same(l,images['left/'+key]); same(r,images['right/'+key])
        elif layout=='sideBySide':
            image=images[layout+'/'+key]
            same(l,image.crop((0,0,320,180))); same(r,image.crop((320,0,640,180)))
        elif layout=='topBottom':
            image=images[layout+'/'+key]
            same(l,image.crop((0,0,320,180))); same(r,image.crop((0,180,320,360)))
        else:
            image=images[layout+'/'+key]
            same(image.getchannel('A'),ImageChops.lighter(l.getchannel('A'),r.getchannel('A')))
            assert image.getpixel((94,36))[:3]==(255,0,0)

_,swapped=package(invoke(calibration,'swap.zip','--swap','--range','1:1'))
same(swapped['left/frame_00000001.tiff'],eyes['right/frame_00000001.tiff'])
same(swapped['right/frame_00000001.tiff'],eyes['left/frame_00000001.tiff'])
_,zero=package(invoke(calibration,'zero.zip','--baseline','0','--range','0:0'))
same(*zero.values())
for invalid in [('--baseline','nan'),('--convergence','0'),('--range','48:49'),('--layout','unknown')]:
    dst=invoke(calibration,'invalid.zip',*invalid,fail=True)
    assert not dst.exists()
before=(root/'pair.zip').read_bytes()
invoke(calibration,'pair.zip','--range','0:0',fail=True)
assert before==(root/'pair.zip').read_bytes()

for std,rows,field,aspect,rate in [('palI',576,'top',[16,15],[25,1]),('ntscI',480,'bottom',[8,9],[30000,1001])]:
    meta,fields=package(invoke(calibration,std+'.zip','--range','3:3','--standard',std))
    assert meta['fieldOrder']==field and meta['pixelAspect']==aspect and meta['fps']==rate
    assert meta['height']==rows and meta['width']==720
    img=fields['left/frame_00000003.tiff']
    y=round(rows/2+(36-90)*(rows/240)); y-=y%2
    observed=centroid(img,y+1)-centroid(img,y)
    ideal=(1 if field=='top' else -1)*60*rate[1]/(2*rate[0])*(720/320)
    assert abs(observed-ideal)<.08, (observed,ideal)

controller=movie(root/'controller.mov',3,640,180,'24/1','side by side')
assert controller[0].tobytes()!=controller[-1].tobytes()
assert controller[0].getpixel((94,36))[0]>210 and controller[0].getpixel((414,36))[0]<20
ntsc=invoke(calibration,'ntsc.mov','--layout','topBottom','--standard','ntsc','--range','0:1')
movie(ntsc,2,720,960,'30000/1001','top and bottom','8:9')
dayzip=invoke(day,'Daybreak-eyes.zip','--range','23:23','--layout','pair')
_,dayimages=package(dayzip)
for key, image in dayimages.items():
    image.save(root/('Daybreak-'+key.split('/')[0]+'.png'))
mov=invoke(day,'Daybreak.mov')
frames=movie(mov,48,1280,360,'24/1','side by side')
for img in frames:
    assert img.crop((0,0,640,360)).tobytes()!=img.crop((640,0,1280,360)).tobytes()
assert len({hashlib.sha256(img.tobytes()).hexdigest() for img in frames})==48
for i, eye in enumerate(['left','right']):
    side=frames[23].crop((i*640,0,(i+1)*640,360))
    sample=dayimages[eye+'/frame_00000023.tiff'].convert('RGB')
    diff=ImageChops.difference(side,sample)
    assert sum(sum((k%256)*n for k,n in enumerate(channel.histogram())) for channel in diff.split())/(640*360*3)<4

# Force an interrupted write after the temporary container is open.
task=subprocess.Popen([str(cli),str(day),str(root/'cancel.mov')],stdout=subprocess.PIPE,stderr=subprocess.PIPE)
for _ in range(1200):
    if any(root.glob('.stereo-*.tmp')): break
    assert task.poll() is None
    time.sleep(.005)
task.send_signal(signal.SIGTERM)
task.communicate(timeout=60)
assert task.returncode==130 and not (root/'cancel.mov').exists() and not any(root.glob('.stereo-*.tmp'))
report={
    'raster':'librsvg/Cairo + Swift; not Metal',
    'TIFF independently decoded':seen,'MOV frames independently decoded':len(controller)+len(frames)+2,
    'near, convergence, far, mask expected px':expected,'observed px (3 frames)':samples,
    'maximum disparity error px':maxerr,'independent RGB+A plates':24,
    'daybreak':{'frames':48,'rate':24,'raster':[1280,360],'st3d':'side by side','different eyes at every frame':True,
                'sha256':hashlib.sha256(mov.read_bytes()).hexdigest()},
    'weave verified':['PAL 576i top-first','NTSC 480i bottom-first'],
    'cancelled exit':task.returncode}
(root/'verified.json').write_text(json.dumps(report,indent=2)+'\n')
print('PASS independently decoded stereo TIFFs, channels, field order, 53 MOV frames:',json.dumps(report))
