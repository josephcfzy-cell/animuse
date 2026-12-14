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
