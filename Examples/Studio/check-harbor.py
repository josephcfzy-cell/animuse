#!/usr/bin/env python3
"""Check the actual built-in actor cut, lighthouse sync, ferry and exported MP4."""
import argparse
import hashlib
import json
import math
from pathlib import Path
import subprocess as sp
import sys
import zipfile

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'Cinema'))
import render


def verify(data, folder):
    with zipfile.ZipFile(folder/'Harbor.animuse-pack') as z:
        p = json.loads(z.read('project.json'))
        assert z.read('audio/' + p['audio']['fileName']) == (folder/'Harbor.wav').read_bytes()
    fps, n = data['fps'], data['n']-1
    cuts = [int(m['time']*fps) for m in p['markers']]
    assert (fps, n, cuts) == (24, 480, [0, 96, 156, 228, 300, 360])
    tags = ['cinema-harbor', 'harbor-signal', 'harbor-ripples', 'harbor-gulls', 'harbor-ferry', 'harbor-pier']
    # Only this fixture's negative-order scene planes precede the character.
    ordered = sorted((l for l in p['layers'] if l['order'] < -50), key=lambda l:l['order'])
    assert len(ordered) == 36
    groups = {tag: [data['layers'][i] for i,l in enumerate(ordered) if tag in l['tags']] for tag in tags}
    assert all(len(group)==6 for group in groups.values())
    beacon, ferry, registration = [], [], []
    previous = None
    for f in range(n):
        ix = sum(c <= f for c in cuts)-1
        z, cx, cy = data['cam'][3*f:3*f+3]
        for tag, group in groups.items():
            assert [i for i, row in enumerate(group) if row['o'][f]>0] == [ix], (f, tag)

        def position(tag, x, y, r=1):
            a,b,c,d,tx,ty = groups[tag][ix]['m'][6*f:6*f+6]
            u, v = 960+(x-960)*r, 540+(y-540)*r
            return z*(a*u+c*v+tx)+cx, z*(b*u+d*v+ty)+cy

        x,y = position('cinema-harbor',1320,302)
        beam = position('harbor-signal',1320,302,0.42)
        error = math.hypot(x-beam[0], y-beam[1])
        registration.append(error)
        beacon.append((x,y))
        # The lamp is always on the right; the flash belongs to the same housing,
        # even through moving close-ups. One low-resolution source should not drift
        # into the sea or reappear after its cut.
        assert 960 < x < 1920 and 0 < y < 1080, (f,x,y)
        assert error < 3, (f,error)
        # Undo camera scale and translation before checking motion. A cut can
        # intentionally move a boat on screen but may never rewind it in the bay.
        bow = position('harbor-ferry',1077,630)
        origin = position('cinema-harbor',1077,630)
        scale = groups['cinema-harbor'][ix]['m'][6*f]*z
        offset = (bow[0]-origin[0])/scale
        if previous is not None:
            assert -0.3 <= previous-offset < 4.5, (f,previous,offset)
        previous = offset
        ferry.append(bow[0])
    assert ferry[0] > 1920 and 960 < ferry[-1] < 1500
    return {'fps':fps, 'frames':n, 'cuts':cuts, 'layers':len(p['layers']), 'bones':len(p['bones']),
            'planeFrameChecks':n*len(groups),
            'beaconScreenX':[round(min(x for x,y in beacon),1),round(max(x for x,y in beacon),1)],
            'beaconScreenY':[round(min(y for x,y in beacon),1),round(max(y for x,y in beacon),1)],
            'maxLampErrorPx':round(max(registration),3),
            'firstFerryBowFrame':next(i for i,x in enumerate(ferry) if x<1920),
            'ferryBowEndPx':round(ferry[-1],1)}


def movie(path, report):
    stamps = json.loads(sp.check_output(['ffprobe','-v','error','-select_streams','v:0',
        '-show_entries','frame=best_effort_timestamp_time','-of','json',str(path)]))['frames']
    assert len(stamps)==report['frames'] and all(
        abs(float(row['best_effort_timestamp_time'])-i/report['fps']) < 0.00001 for i,row in enumerate(stamps))
    result = sp.check_output(['ffmpeg','-v','error','-xerror','-nostdin','-i',str(path),
                              '-map','0:v:0','-f','framemd5','-']).decode()
    frame_hashes = [row.split(',')[-1] for row in result.splitlines() if row and not row.startswith('#')]
    assert len(frame_hashes)==report['frames'] and len(set(frame_hashes))>=len(frame_hashes)*0.95
    report['distinctDecodedFrames']=len(set(frame_hashes))
    report['mp4SHA256']=hashlib.sha256(path.read_bytes()).hexdigest()


if __name__=='__main__':
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument('folder', type=Path)
    ap.add_argument('--project-only', action='store_true')
    args=ap.parse_args()
    _, _, data=render.extract(args.folder/'Harbor.preview.html')
    report=verify(data, args.folder)
    if not args.project_only:
        movie(args.folder/'Harbor.mp4', report)
    print(json.dumps(report,indent=2))
