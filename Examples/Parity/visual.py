#!/usr/bin/env python3
"""Render the two editable Parity fixtures via Animuse HTML and join a review copy.

This is deliberately not an AVFoundation or native iPhone render-queue test.
Run only with local fixtures emitted and round-tripped by make.sh.
"""
import argparse
import json
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'Cinema'))
import render


def run(directory, jobs):
    for name, switch in [('Shot-A', 2), ('Shot-B', 1.5)]:
        html = directory / (name + '.preview.html')
        page, svg, data = render.extract(html)
        render.movie(html, svg, page, data, directory / (name + '.mp4'), jobs,
                     seconds=4, cuts=(0, switch), stem=name, title=name, dimensions=(960, 540))
        frames = [0, int(switch * 24) - 1, int(switch * 24), 76]
        render.board(html, svg, data, directory / (name + '-board.jpg'), jobs, frames)
    join(directory)


def join(directory):
    output = directory / 'Observatory-Review.mp4'
    subprocess.run(['ffmpeg', '-nostdin', '-v', 'error', '-y',
                    '-i', str(directory / 'Shot-A.mp4'), '-i', str(directory / 'Shot-B.mp4'),
                    '-i', str(directory / 'Shot-A.wav'), '-i', str(directory / 'Shot-B.wav'),
                    '-filter_complex', '[0:v][1:v]concat=n=2:v=1:a=0[v];[2:a][3:a]concat=n=2:v=0:a=1[a]',
                    '-map', '[v]', '-map', '[a]', '-c:v', 'libx264', '-pix_fmt', 'yuv420p',
                    '-preset', 'fast', '-crf', '17', '-threads', '3', '-c:a', 'aac',
                    '-b:a', '160k', '-movflags', '+faststart', str(output)], check=True)
    streams = json.loads(subprocess.check_output(['ffprobe', '-v', 'error', '-count_frames', '-show_streams',
                                                   '-of', 'json', str(output)], text=True))['streams']
    video, audio = (next(x for x in streams if x['codec_type'] == k) for k in ('video', 'audio'))
    assert (video['width'], video['height'], video['r_frame_rate'], int(video['nb_read_frames'])) == (960, 540, '24/1', 192)
    assert (audio['sample_rate'], audio['channels']) == ('48000', 2)
    assert all(abs(float(x['duration']) - 8) < 0.001 for x in (video, audio))
    subprocess.run(['ffmpeg', '-nostdin', '-v', 'error', '-xerror', '-i', str(output), '-f', 'null', '-'], check=True)
    print(f'PASS visual acceptance: {output.name}, 192 decoded frames, 8 s, 48 kHz stereo.')


if __name__ == '__main__':
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('directory', type=Path)
    p.add_argument('--jobs', default=3, type=int, choices=range(1, 9))
    args = p.parse_args()
    run(args.directory, args.jobs)
