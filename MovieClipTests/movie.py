"""Generate a synthetic fixture on demand. Test-only MOV decoder; not the iOS runtime."""
import json, math, struct, subprocess, sys
from fractions import Fraction
from pathlib import Path

root = Path(sys.argv[2])
ff = ["ffmpeg","-nostdin","-loglevel","error","-threads","1","-filter_threads","1"]
w,h,n,sp = 96,64,18,2002  # exactly 48 kHz / (24000/1001 Hz)
src = root/"fixture.mov"
if sys.argv[1] == "make":
    audio, rgb = bytearray(),bytearray()
    for k in range(n):
        # Distinct background per frame, plus a moving asymmetric 17px target.
        for y in range(h):
            for x in range(w):
                a,b = x-(20+3*k),y-33
                pattern = ((17*a+31*b+3*a*b)%41)
                if abs(a)<=8 and abs(b)<=8:
                    v = (175 if a*a+b*b<44 else 36) + pattern
                    if a<0 and b<0: v = 110+pattern
                    rgb += bytes((v,v,min(255,v+19)))
                else:
                    rgb += bytes((21+6*k,34+2*k,110+6*k))
        for j in range(sp):
            # Stereo pulses ascend on the left and descend on the right,
            # carrying a sample-level picture sync witness in both directions.
            a = 4000+k*600 if j==160 else round(600*math.sin(2*math.pi*(320+12*k)*j/48000))
            b = -13500+k*500 if j==350 else round(450*math.sin(2*math.pi*(620-10*k)*j/48000))
            audio.extend(struct.pack('<hh',a,b))
    (root/'tone.raw').write_bytes(audio)
    subprocess.run(ff+['-y','-f','rawvideo','-pix_fmt','rgb24','-s','96x64','-framerate','24000/1001','-i','-',
                    '-f','s16le','-ar','48000','-ac','2','-i',str(root/'tone.raw'),
                    '-c:v','libx264','-pix_fmt','yuv420p','-crf','12','-threads','1','-c:a','pcm_s16le',str(src)],input=rgb,check=True)
    subprocess.run(ff+['-y','-i',str(src),'-an','-c:v','copy',str(root/'silent.mov')],check=True)
    # A second sound design on the same H.264 picture. Each channel
    # carries its own continuous pitch and the energy swaps with frame 9.
    # The target position on frame 9 is an independent visual sync marker.
    track = bytearray()
    for i in range(n*sp):
        lead = 11000 if i < 9*sp else 2200
        tail = 2200 if i < 9*sp else 11000
        track += struct.pack('<hh', round(lead*math.sin(2*math.pi*440*i/48000)),
                             round(tail*math.sin(2*math.pi*660*i/48000)))
    (root/'pitch.pcm').write_bytes(track)
    subprocess.run(ff+['-y','-i',str(src),'-f','s16le','-ar','48000','-ac','2','-i',str(root/'pitch.pcm'),
                        '-map','0:v:0','-map','1:a:0','-c:v','copy','-c:a','pcm_s16le',str(root/'pitch.mov')],check=True)
elif sys.argv[1] == "decode":
    # Exact fixture time stamps verified independently, not assumed from labels.
    probe = json.loads(subprocess.check_output(['ffprobe','-v','error','-select_streams','v:0',
              '-show_entries','stream=width,height,time_base:frame=pts','-of','json',str(src)]))
    stream = probe['streams'][0]
    assert stream['width']==w and stream['height']==h and len(probe['frames'])==n
    assert [Fraction(stream['time_base'])*f['pts'] for f in probe['frames']] == [Fraction(1001*k,24000) for k in range(n)]
    if sys.argv[3]=='pixels':
        subprocess.run(ff+['-y','-i',str(src),'-map','0:v:0','-fps_mode','passthrough','-threads','1',
                           '-start_number','0',str(root/'image-%02d.png')],check=True)
    if sys.argv[4]=='audio':
        result = subprocess.run(ff+['-y','-i',str(src),'-map','0:a:0?','-f','s16le','-ar','48000','-ac','2',str(root/'stereo.pcm')],stderr=subprocess.PIPE)
        if result.returncode: (root/'stereo.pcm').write_bytes(b'')
else:
    raise ValueError('unknown action')
