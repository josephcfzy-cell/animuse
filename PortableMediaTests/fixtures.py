"""Produce small original test cards, one silent source reel and two PCM cues.
No camera, microphone, network or real project is required."""
import math, pathlib, shutil, subprocess, sys, wave, struct, zlib
root=pathlib.Path(sys.argv[1])
a=root/'A'; b=root/'B'; a.mkdir(parents=True,exist_ok=True); b.mkdir(parents=True,exist_ok=True)
def png(path,w,h,color):
    def chunk(kind,payload):
        return struct.pack('>I',len(payload))+kind+payload+struct.pack('>I',zlib.crc32(kind+payload)&0xffffffff)
    pix=b''.join(b'\0'+b''.join(bytes(color(x,y)) for x in range(w)) for y in range(h))
    path.write_bytes(b'\x89PNG\r\n\x1a\n'+chunk(b'IHDR',struct.pack('>IIBBBBB',w,h,8,2,0,0,0))+chunk(b'IDAT',zlib.compress(pix,9))+chunk(b'IEND', b''))
def audio(name,f,dur=1):
    with wave.open(str(a/name),'wb') as fp:
        fp.setparams((1,2,16000,0,'NONE','not compressed'))
        fp.writeframes(b''.join(struct.pack('<h',int(8000*math.sin(2*math.pi*f*i/16000)*math.sin(math.pi*i/(16000*dur))**2)) for i in range(int(dur*16000))))
def background(x,y):
    if x==7 or y==7 or x==312 or y==184: return (71,124,142)
    if x>7 and x<313 and y>7 and y<184:
        if (x-234)**2+(y-47)**2 < 24**2: return (255,192,98)
        if 147<y<153 and x%12<6: return (111,198,201)
        if y>136+8*math.sin(x/28.): return (17,64,80)
        if y>117+15*math.sin(x/25.): return (29,98,113)
        if y>85+17*math.sin(x/30.): return (49,118,132)
        if (x*397+y*55)%919==42: return (230,232,187)
    return (9+y//7,20+y//4,47+y//3)
png(a/'matte.png',320,192,background)
png(a/'new.png',320,192,lambda x,y: tuple(reversed(background(x,y))))
png(a/'empty.png',96,54,lambda x,y:(9,20,47))
png(a/'dusk.png',320,192,lambda x,y: tuple((channel+40)%256 for channel in background(x,y)))
audio('last.wav',880); audio('song.wav',440); audio('short.wav',900,.08); audio('alt.wav',659.25)
for f in range(8):
    def spot(x,y):
        xx=x-(12+f*10); yy=y-(30-14*math.sin(f*math.pi/7))
        if xx**2+yy**2<55: return (250,188,74)
        if -30<xx<-7 and abs(yy)<2: return (196,114,61)
        if x<2 or x>=94 or y<2 or y>=52: return (115,200,193)
        return (9,20,47)
    png(a/('frame%02d.png'%f),96,54,spot)
subprocess.run(['ffmpeg','-y','-loglevel','error','-framerate','8','-i',str(a/'frame%02d.png'),'-an','-pix_fmt','yuv420p','-c:v','libx264','-threads','1','-crf','16',str(a/'roll.mp4')],check=True)
for old,renamed in [('song.wav','cue-17.wav'),('matte.png','plate-V9.png'),('roll.mp4','moving-light.mp4')]:
    shutil.copy2(a/old,b/renamed)
