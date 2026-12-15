"""Black-box test of the shipped reel command, including silent gaps and actual decoded PTS/PCM."""
from pathlib import Path
import base64, json, shutil, subprocess, sys, zipfile
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'ReelRenderTests'))
from verify import fixture, hashes, pcm, check, stream, correlation, sine, rms, sha


def write(path, doc, sound):
    with zipfile.ZipFile(path, 'w', zipfile.ZIP_STORED) as out:
        if sound:
            out.writestr('audio/cue.wav', sound)
        out.writestr('project.json', json.dumps(doc, separators=(',', ':')))


def make(root, nominal, index, count):
    path = fixture(root, index, count, nominal)
    with zipfile.ZipFile(path) as src:
        doc = json.loads(src.read('project.json'))
        sound = src.read('audio/cue.wav') if index != 1 else None
    doc.update(version=2, frameRateDenominator=1001, duration=count*1001/(nominal*1000))
    doc['layers'][0]['anim']['x']['keys'][-1]['time'] = (count-1)*1001/(nominal*1000)
    doc['camera'].pop('exposure')
    write(path, doc, sound)
    return path


def render(exe, out, shots, *flags):
    cmd = [exe, '--output', out, *flags, *shots]
    result = subprocess.run(cmd, text=True, capture_output=True, timeout=240)
    check(result.returncode == 0, (cmd, result.stdout, result.stderr))
    entries = [json.loads(line) for line in result.stdout.splitlines()]
    return [out / item['file'] for item in entries if item['event'] in ('completed', 'reused')]


def timing(path, count, num):
    stream0 = stream(path)[0]
    check(stream0['time_base'] == f'1/{num}' and stream0['duration_ts'] == count*1001 and
          stream0['avg_frame_rate'] == f'{num}/1001', stream0)
    data = subprocess.check_output(['ffprobe', '-v', 'error', '-select_streams', 'v:0',
        '-show_entries', 'frame=pts', '-of', 'json', path])
    actual = [f['pts'] for f in json.loads(data)['frames']]
    check(actual == [i*1001 for i in range(count)], 'wrong decoded PTS')


def test(exe, root, nominal):
    folder = root / str(nominal)
    folder.mkdir(parents=True, exist_ok=False)
    num = 1000 * nominal
    sizes = [nominal + 3, nominal // 2 + 1, nominal + 7]
    shots = [make(folder, nominal, i, n) for i, n in enumerate(sizes)]
    out = folder / 'render'
    files = render(exe, out, shots, '--segment-seconds', '1')
    check(len(files) == 4, 'missing reel')
    for p, n in zip(files, sizes + [sum(sizes)]):
        timing(p, n, num)
    full = hashes(files[-1])
    check(full == sum([hashes(p) for p in files[:-1]], []) and len(set(full)) > 30,
          'reel picture sequence changed or lacks motion')
    boundaries = [(sum(sizes[:n]) * 48000 * 1001 + num//2)//num for n in range(4)]
    a, b, c, d = boundaries
    audio = pcm(files[-1], d)
    left, right = audio[::2], audio[1::2]
    corr = []
    for track, freq, start, end in [(left,440,a,b-8192), (right,880,c,d)]:
        times = range(2048, end - start - 2048)
        corr.append(round(correlation([track[start+i] for i in times], [sine(i,freq) for i in times]), 6))
    check(min(corr) > .99, ('tone or channel mismatch', corr))
    check(max(rms(track[b+2048:c-2048]) for track in (left,right)) < 3, 'silent gap moved')
    reused = render(exe, out, shots, '--segment-seconds', '1', '--resume')
    check(reused == files, 'checkpoint did not restore the same files')
    movie = root / f'Timebase-{num}-1001.mp4'
    shutil.copyfile(files[-1], movie)
    # A second route starts from an editable master EDL with two embedded
    # sources. This is not a concatenation of already encoded videos.
    with zipfile.ZipFile(shots[0]) as active:
        doc = json.loads(active.read('project.json'))
        wav = active.read('audio/cue.wav')
    sources = [dict(name=f'Clip {i}', frames=sizes[i], hasAudio=i == 2,
        pack=base64.b64encode(shots[i].read_bytes()).decode('ascii')) for i in (1,2)]
    cuts = [dict(source=i, start=0, count=count, scene=f'Cut {i}', gain=1,
                 lead=0,tail=0,fadeIn=0,fadeOut=0) for i,count in enumerate(sizes)]
    doc.update(filmMaster=dict(fps=nominal,frameRateDenominator=1001,sources=sources,cuts=cuts))
    pack = root / f'Timebase-{num}-1001.animuse-pack'
    write(pack,doc,wav)
    master, = render(exe,folder/'master',[pack],'--master')
    timing(master,sum(sizes),num)
    mixed = pcm(master,d)
    check(correlation(mixed,audio) > .999, 'EDL and reel diverged')
    result = dict(rate=f'{num}/1001', frames=sum(sizes), ptsStep=1001, trackTimescale=num,
        masterComparedPCM=round(correlation(mixed,audio),6), sourcePackSHA256=sha(pack),
        shotFrames=sizes, audioSampleBoundaries48k=boundaries, stereoToneCorrelations=corr,
        decodedPictureHashesMatched=len(full), resumedFiles=len(reused), sha256=sha(movie))
    print('PASS', result, flush=True)
    return result


def high_rate(exe, root, fps):
    """Run real source documents through segmented Swift render, reel and EDL.
    Decode frame stamps, marker travel, channel timing, padding and the silent middle.
    """
    from verify import prove, timing as integer_timing, sample
    folder = root / f'int-{fps}'
    folder.mkdir(parents=True, exist_ok=False)
    sizes = [fps + 3, fps // 2 + 1, fps + 7]
    shots = [fixture(folder, i, n, fps) for i, n in enumerate(sizes)]
    out = folder / 'render'
    files = render(exe, out, shots, '--segment-seconds', '1')
    check(len(files) == 4, 'missing high-rate movie')
    result = prove(out, sizes, fps)
    for path, count in zip(files, sizes + [sum(sizes)]):
        integer_timing(path, count, fps)
    check(result['distinctPictures'] == sum(sizes), 'loss of individual high-rate pictures')
    check(render(exe, out, shots, '--segment-seconds', '1', '--resume') == files,
          'high-rate resume changed files')
    with zipfile.ZipFile(shots[0]) as z:
        doc = json.loads(z.read('project.json'))
        cue = z.read('audio/cue.wav')
    sources = [dict(name=f'Clip {i}', frames=sizes[i], hasAudio=i == 2,
                    pack=base64.b64encode(shots[i].read_bytes()).decode('ascii')) for i in (1, 2)]
    cuts = [dict(source=i, start=0, count=n, scene=f'Shot {i}', gain=1,
                 lead=0, tail=0, fadeIn=0, fadeOut=0) for i, n in enumerate(sizes)]
    doc.update(filmMaster=dict(fps=fps, sources=sources, cuts=cuts))
    pack = folder / 'master.animuse-pack'
    write(pack, doc, cue)
    master, = render(exe, folder / 'master', [pack], '--master')
    integer_timing(master, sum(sizes), fps)
    count = sample(sum(sizes), fps)
    result['masterPCMCorrelation'] = round(correlation(pcm(files[-1], count), pcm(master, count)), 6)
    check(result['masterPCMCorrelation'] > .999, 'EDL/reel audio mismatch')
    print('PASS integer high-rate reel and EDL', result, flush=True)
    return result


if __name__ == '__main__':
    exe, root = Path(sys.argv[1]).resolve(), Path(sys.argv[2]).resolve()
    root.mkdir(parents=True, exist_ok=True)
    data = [test(exe, root, fps) for fps in (24,30,60)]
    data += [high_rate(exe, root, fps) for fps in (90,120)]
    (root / 'decoded.json').write_text(json.dumps(data, indent=2)+'\n')
