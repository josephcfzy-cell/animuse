import io,json,sys,subprocess,zipfile,tempfile
from PIL import Image
from pathlib import Path
with zipfile.ZipFile(sys.argv[1]) as z:
    assert z.testzip() is None
    assert z.namelist()==['Cut.mp4','First.jpg','Last.tiff','Jobs.json']
    assert all(i.compress_type==zipfile.ZIP_STORED for i in z.infolist())
    jobs=json.loads(z.read('Jobs.json'))['jobs']
    assert jobs[0]==dict(first=2,last=37,source='Scene.animuse-pack',audio=True,format='mp4',expectClock='30000/1001')
    for filename,kind in [('First.jpg','JPEG'),('Last.tiff','TIFF')]:
        im=Image.open(io.BytesIO(z.read(filename)))
        assert im.format==kind
        im.load()
    with tempfile.TemporaryDirectory() as t:
        file=Path(t)/'Movie.mp4';file.write_bytes(z.read('Cut.mp4'))
        video,audio=json.loads(subprocess.check_output(['ffprobe','-v','error','-show_streams','-of','json',file]))['streams']
        assert video['codec_name']=='h264' and int(video['nb_frames'])==36 and video['time_base']=='1/30000'
        assert audio['codec_name']=='aac' and audio['duration_ts']==57658
print('PASS mixed archive independent ZIP CRC, JPEG/TIFF decode, H.264 and stereo 48 kHz AAC metadata.')

# Verify archive layout against original, absolute frame numbers, not 0-based
# indices per clip. Inspect all frames independently from the Swift writer.
import xml.etree.ElementTree as ET
root = Path(sys.argv[1]).parent
reference = None
if len(sys.argv) > 2:
    import wave, numpy as np
    with zipfile.ZipFile(sys.argv[2]) as source, wave.open(io.BytesIO(source.read("audio/Stem.wav")), "rb") as payload:
        assert (payload.getframerate(),payload.getnchannels(),payload.getsampwidth()) == (48000,2,2)
        reference = np.frombuffer(payload.readframes(payload.getnframes()),dtype="<i2").reshape(-1,2)
def samples(f):
    return (f * 48000 * 1001 + 15000) // 30000
for kind, sound in [('svg', True), ('tiff16', False)]:
    path = root / ('Cuts-' + kind + '.zip')
    with zipfile.ZipFile(path) as z, tempfile.TemporaryDirectory() as t:
        assert z.testzip() is None
        rows = json.loads(z.read('Jobs.json'))['jobs']
        assert len(rows) == 8 and len(z.namelist()) == 42
        first_frame = None
        expected_names = []
        for i, start in enumerate((2, 15, 28)):
            end = min(start + 13, 38)
            tag = f'Cut-{i+1:03d}'
            expected_names.append(tag+'.mp4')
            entry = rows[i*2]
            frame_list = rows[i*2+1]
            ext = 'svg' if kind == 'svg' else 'tiff'
            assert entry['first'] == start and entry['last'] == end - 1 and entry['audio'] == sound
            assert frame_list['first'] == start and frame_list['last'] == end - 1 and frame_list['format'] == ext
            assert frame_list['transparent'] and frame_list['loose'] and frame_list['expectClock'] == '30000/1001'
            assert frame_list['profile'] == ('standard' if kind == 'svg' else 'tiff16-packbits')
            target = Path(t)/(tag+'.mp4')
            target.write_bytes(z.read(tag+'.mp4'))
            result = json.loads(subprocess.check_output(['ffprobe','-v','error','-show_streams','-show_frames','-of','json',target]))
            video,*tracks = result['streams']
            assert video['codec_name'] == 'h264' and video['time_base'] == '1/30000'
            assert [f['pts'] for f in result['frames'] if f['media_type']=='video'] == [k*1001 for k in range(end-start)]
            assert len(tracks) == int(sound)
            if sound:
                assert tracks[0]['sample_rate'] == '48000' and tracks[0]['channels'] == 2
                assert abs(int(tracks[0]['duration_ts'])-(samples(end)-samples(start))) <= 1
                if reference is not None:
                    target_audio = reference[samples(start):samples(end)]
                    raw = subprocess.check_output(['ffmpeg','-v','error','-i',target,'-map','0:a:0','-f','s16le','-'])
                    decoded = np.frombuffer(raw,dtype='<i2').reshape(-1,2)
                    assert len(decoded) >= len(target_audio)-1
                    n = min(len(decoded),len(target_audio))
                    correlations = [float(np.corrcoef(decoded[:n,c],target_audio[:n,c])[0,1]) for c in (0,1)]
                    assert min(correlations) > 0.99, (tag, correlations)
                    print(f'  {tag}: {n} samples; minimum L/R correlation {min(correlations):.6f}')
            for frame in range(start, end):
                name = f'{tag}/frame_{frame:05d}.{ext}'
                expected_names.append(name)
                data = z.read(name)
                if ext == 'svg':
                    doc = ET.fromstring(data)
                    assert doc.tag.endswith('svg') and any(node.tag.endswith('path') for node in doc.iter())
                else:
                    im = Image.open(io.BytesIO(data))
                    assert im.format == 'TIFF' and im.tag_v2[258] == (16,16,16,16) and im.tag_v2[259] == 32773
                    im.load()
                    assert (im.width + (im.width & 1), im.height + (im.height & 1)) == (int(video['width']), int(video['height']))
                if frame == 2:
                    first_frame = data
                elif frame == 37:
                    assert data != first_frame
        assert expected_names + ['First.jpg','Last.tiff','Jobs.json'] == z.namelist()
        print(f'PASS {kind}: independent ZIP CRC, 36 frame payloads and 3 movies, NTSC PTS, sound={sound}.')
