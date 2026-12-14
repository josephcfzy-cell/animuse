#!/usr/bin/env python3
"""Two uncropped app renders, one frame counter and two 80px label strips."""
import argparse
import filecmp
import json
import os
from pathlib import Path
import subprocess as sp
import tempfile
import zipfile

from PIL import Image, ImageDraw, ImageFont

HERE = Path(__file__).resolve().parent
W, H, STRIP, FPS = 1280, 720, 80, 24


def verify(movie, size, frames):
    info = json.loads(sp.check_output(['ffprobe', '-v', 'error', '-show_streams', '-of', 'json', str(movie)]))
    video, sound = info['streams']
    if not ((video['width'], video['height']) == size and video['pix_fmt'] == 'yuv420p'
            and video['codec_name'] == 'h264' and int(video['nb_frames']) == frames
            and video['avg_frame_rate'] == f'{FPS}/1' and video['r_frame_rate'] == f'{FPS}/1'
            and sound['channels'] == 2 and int(sound['sample_rate']) == 48000 and sound['codec_name'] == 'aac'
            and all(abs(float(s['duration']) - frames / FPS) < .01 and
                    abs(float(s['start_time'])) < .01 for s in (video, sound))):
        raise ValueError(f'Unexpected media format or timing: {movie}')
    # nb_frames and average rate alone do not rule out dropped/duplicated PTS.
    pts = json.loads(sp.check_output(['ffprobe', '-v', 'error', '-select_streams', 'v:0',
                                     '-show_entries', 'frame=best_effort_timestamp_time',
                                     '-of', 'json', str(movie)]))['frames']
    if len(pts) != frames or any(abs(float(f['best_effort_timestamp_time']) - i / FPS) > .00001
                                for i, f in enumerate(pts)):
        raise ValueError(f'Presentation timestamps do not match the storyboard: {movie}')


def strips(story, font):
    # Labels occupy their own rows; the actual pictures never get overlaid.
    heading = ImageFont.truetype(font, 42)
    caption = ImageFont.truetype(font, 34)
    counter = ImageFont.truetype(font, 30)
    frame = 0
    for number, shot in enumerate(story['shots'], 1):
        base = Image.new('RGB', (W, 2 * STRIP), '#0A111A')
        ink = ImageDraw.Draw(base)
        for y, letter, name, color in [(0, 'A', '旧版', '#D3DCE7'), (STRIP, 'B', '新版', '#75E4D7')]:
            line = y + STRIP // 2 - 2
            ink.rounded_rectangle((28, y + 15, 78, y + 63), 10, fill=color)
            ink.text((53, line), letter, fill='#0A111A', font=caption, anchor='mm')
            ink.text((98, line), name, fill=color, font=heading, anchor='lm')
            ink.line((218, y + 21, 218, y + 57), fill='#394453', width=2)
            ink.text((250, line), f"{number:02}    {shot['title']}", font=caption, fill='#EBF1FA', anchor='lm')
        for _ in range(round(shot['duration'] * FPS)):
            labels = base.copy()
            ink = ImageDraw.Draw(labels)
            for y in [0, STRIP]:
                ink.text((W - 30, y + STRIP // 2 - 2), f'F  {frame:03}   /   {FPS} fps', font=counter,
                         fill='#A6B6C9', anchor='rm')
            yield labels.tobytes()
            frame += 1


def compare(old, new, output, font):
    storyboard = HERE / 'LastLight.storyboard.json'
    source = storyboard.read_bytes()
    story = json.loads(source)
    frames = story['duration'] * FPS
    if filecmp.cmp(old / 'LastLight.mp4', new / 'LastLight.mp4', shallow=False):
        raise ValueError('Expected two different releases, not the same film twice.')
    if not filecmp.cmp(old / 'LastLight.wav', new / 'LastLight.wav', shallow=False):
        raise ValueError('The two release builds did not use the same PCM score.')
    command = ['ffmpeg', '-nostdin', '-v', 'error', '-xerror', '-filter_complex_threads', '2']
    for folder in [old, new]:
        if (folder / storyboard.name).read_bytes() != source:
            raise ValueError(f'Storyboard bytes differ in {folder}; rebuild both from the same JSON')
        with zipfile.ZipFile(folder / 'LastLight.animuse-pack') as archive:
            project = json.loads(archive.read('project.json'))
        tags = {tag for layer in project['layers'] for tag in layer['tags']}
        if ('profile-right' in tags) != (folder == new) or ('clock-tower' in tags) != (folder == new):
            raise ValueError('Expected the pre-profile release as A and the new profile/city release as B')
        video = folder / 'LastLight.mp4'
        if output.resolve() == video.resolve():
            raise ValueError('Choose a different output path from the sources')
        verify(video, (1920, 1080), frames)
        command += ['-threads', '2', '-i', str(video)]
    # Match both images with the SAME scaler, no change of speed, crop or grade.
    filters = (
        f'[0:v]scale={W}:{H}:flags=lanczos+accurate_rnd,setsar=1[old];'
        f'[1:v]scale={W}:{H}:flags=lanczos+accurate_rnd,setsar=1[new];'
        '[2:v]scale=out_color_matrix=bt709:out_range=tv,format=yuv420p,split[top][bottom];'
        f'[top]crop={W}:{STRIP}:0:0[head];[bottom]crop={W}:{STRIP}:0:{STRIP}[mid];'
        '[head][old][mid][new]vstack=inputs=4:shortest=1[v]'
    )
    command += ['-f', 'rawvideo', '-pixel_format', 'rgb24', '-video_size', f'{W}x{2*STRIP}',
                '-framerate', str(FPS), '-i', '-', '-filter_complex', filters, '-map', '[v]', '-map', '1:a:0',
                '-c:a', 'copy', '-c:v', 'libx264', '-threads', '3', '-profile:v', 'high', '-level:v', '4.1',
                '-preset', 'fast', '-crf', '16', '-g', str(FPS * 2), '-colorspace', 'bt709', '-color_primaries', 'bt709',
                '-color_trc', 'bt709', '-color_range', 'tv', '-movflags', '+faststart', '-map_metadata', '-1',
                '-metadata', 'title=钟楼还亮着 · Animuse 同分镜对照']
    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=output.parent) as work:
        temp = Path(work) / 'compare.mp4'
        with sp.Popen(command + [str(temp)], stdin=sp.PIPE) as enc:
            for row in strips(story, font):
                enc.stdin.write(row)
            enc.stdin.close()
            if enc.wait() != 0:
                raise ValueError('FFmpeg did not finish the comparison')
        verify(temp, (W, 2 * (H + STRIP)), frames)
        sp.run(['ffmpeg', '-nostdin', '-v', 'error', '-xerror', '-i', str(temp),
                '-map', '0:v', '-map', '0:a', '-f', 'null', '-'], check=True)
        os.replace(temp, output)
    print(f'{output}: checked {frames} synchronized frames, 1280×1600; new soundtrack copied without re-encoding.')


if __name__ == '__main__':
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('old', type=Path)
    ap.add_argument('new', type=Path)
    ap.add_argument('output', type=Path)
    ap.add_argument('--font', default='/usr/share/fonts/opentype/noto/NotoSansCJK-Bold.ttc',
                    help='Chinese typeface file for the two labels')
    args = ap.parse_args()
    compare(args.old, args.new, args.output, args.font)
