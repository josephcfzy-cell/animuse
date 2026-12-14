import math, pathlib, json, hashlib, base64, zipfile, sys, shutil, subprocess, wave, struct, re, io
root = pathlib.Path(sys.argv[1])
out = root/'out'
with zipfile.ZipFile(out/'02-Relinked.animuse-pack') as pack:
    assert pack.testzip() is None
    assert len(pack.namelist())==2
    restored = json.loads(pack.read('project.json'))
    sound=pack.read('audio/'+restored['audio']['fileName'])
proxy=json.loads((out/'01-Proxy.animuse').read_bytes())
html=(out/'03-Playback.html').read_text()
sources={p.suffix:p for p in (out/'Originals').iterdir()}
def digest(data): return hashlib.sha256(data).hexdigest()
for entry,ext in [(restored['layers'][0],'.png'),(restored['layers'][-1],'.mp4'),(restored['audio'],'.wav'),(restored['audioArrangement']['clips'][0]['source'],'.wav')]:
    raw=sources[ext].read_bytes()
    assert entry['externalMedia']=={'sha256':digest(raw),'bytes':len(raw)}
assert sources['.wav'].read_bytes()==sound
with wave.open(io.BytesIO(sound)) as wav:
    assert wav.getframerate()==16000 and wav.getnframes()==16000
    samples=struct.unpack('<16000h',wav.readframes(16000))
    expected_cue=tuple(int(8000*math.sin(2*math.pi*440*i/16000)*math.sin(math.pi*i/16000)**2) for i in range(16000))
    assert samples==expected_cue
assets={a['id']:base64.b64decode(a['pngBase64']) for a in restored['assets']}
assert len(assets)==9
html_images=[base64.b64decode(img) for img in re.findall(r'data:image/png;base64,([^"]*)"',html)]
assert set(html_images)==set(assets.values())
def decode(raw):
    return subprocess.check_output(['ffmpeg','-nostdin','-v','error','-i','pipe:0','-pix_fmt','rgb24','-threads','1','-f','rawvideo','pipe:1'],input=raw)
assert decode(sources['.png'].read_bytes())==decode(assets[restored['layers'][0]['assetID']])
expected=decode(sources['.mp4'].read_bytes())
frames={l['sourceSample']:assets[l['assetID']] for l in restored['layers'] if 'sourceSample' in l}
pixels=b''.join(decode(frames[i]) for i in range(8))
assert len(pixels)==len(expected)==96*54*3*8
error=max(abs(a-b) for a,b in zip(pixels,expected))
assert error<=2,error
assert len(set(a['pngBase64'] for a in proxy['assets']))==1
assert [l['anim'] for l in proxy['layers']]==[l['anim'] for l in restored['layers']]
assert [l['id'] for l in proxy['layers']]==[l['id'] for l in restored['layers']]
assert [l['bounds'] for l in proxy['layers']]==[l['bounds'] for l in restored['layers']]
assert base64.b64decode(re.search(r'data:audio/wav;base64,([^"]*)"',html).group(1))==sound
(out/'README.txt').write_text("""外部媒体重连 · 实例 / Beacon
1. 在 Animuse 导入 01-Proxy.animuse。它故意只带一张暗色代理图，缺少本机音频。
2. 在工程列表 → 媒体管理 → 批量匹配原件，选 Originals 下三个改名的文件，确认四项。
   也可在聊天中输入“打开媒体管理”。必须手动选文件。只重新导入一次工程时，先确认正在编辑哪份副本。
3. 验收：恢复背景、8 帧视频参考、主音轨及一段保留裁剪与声像的混音素材。一次撤销回到代理。
4. 比较用 02-Relinked.animuse-pack 已带恢复后的声音。03-Playback.html 是浏览器参考播放，
   非原生 iOS 视频导出。New-Plate.png 可在背景的“更新版本”中换成新配色。
5. 自动刷新默认关闭。单个媒体确认页主动开启后，仅当前窗口在前台时跟随一个文件。
   不要在文件选择器批量选入 New-Plate.png：它不是原件，整批将被拒绝。
验证：真实 Swift 文档、控制器、指纹、声音副本、前台检查任务和 HTML 输出；Linux 用 FFmpeg
代替苹果编解码器。Apple 文件提供方、AVFoundation 和 iOS 实机尚未验证。
""")
(out/'verification.json').write_text(json.dumps({'host':'Swift on Linux + FFmpeg (not Apple AVFoundation)','original_files':{p.name:digest(p.read_bytes()) for p in sorted(sources.values())},'relinked_targets':4,'reel_frames':8,'video_max_RGB_error':error,'image_pixels_equal':True,'audio_identical':True,'pcm_samples':16000,'undo_mutations':1,'all_layer_ids_bounds_animation_unchanged':True},ensure_ascii=False,indent=2))
print('PASS independent SHA-256, JSON, archive, HTML, PNG plate, 8 video frames max RGB error =',error,'and 16000 identical WAV samples.')

bound=json.loads((out/'04-Bound.animuse').read_bytes())
with zipfile.ZipFile(out/'05-Swapped.animuse-pack') as archive:
    assert archive.testzip() is None
    candidate=json.loads(archive.read('project.json'))
    revised_audio=archive.read('audio/'+candidate['audio']['fileName'])
revised_html=(out/'06-Swapped.html').read_text()
updated={p.suffix:p for p in (out/'Revision').iterdir()}
assert len(updated)==3 and all(updated[k].name==sources[k].name for k in updated)
def items(p):
    return [p['layers'][0],p['layers'][-1],p['audio'],p['audioArrangement']['clips'][0]['source']]
for old,new,ext in zip(items(bound),items(candidate),['.png','.mp4','.wav','.wav']):
    file=updated[ext]
    expected_key=digest(('Animuse/leaf/v1:'+file.name).encode())
    assert old['portableLeaf']==expected_key==new['portableLeaf']
    assert expected_key not in revised_html and file.name not in revised_html
    assert new['externalMedia']['sha256']==digest(file.read_bytes())
assert [l['anim'] for l in bound['layers']]==[l['anim'] for l in candidate['layers']]
assert [l['id'] for l in bound['layers']]==[l['id'] for l in candidate['layers']]
assert revised_audio==updated['.wav'].read_bytes()!=sound
with wave.open(io.BytesIO(revised_audio)) as wav:
    assert wav.getframerate()==16000 and wav.getnframes()==16000
    assert struct.unpack('<16000h',wav.readframes(16000))==tuple(
        int(8000*math.sin(2*math.pi*659.25*i/16000)*math.sin(math.pi*i/16000)**2) for i in range(16000))
assert base64.b64decode(re.search(r'data:audio/wav;base64,([^"]*)"',revised_html).group(1))==revised_audio
revised_assets={a['id']:base64.b64decode(a['pngBase64']) for a in candidate['assets']}
assert {base64.b64decode(x) for x in re.findall(r'data:image/png;base64,([^"]*)"',revised_html)}==set(revised_assets.values())
revised_pixels=decode(revised_assets[candidate['layers'][0]['assetID']])
assert revised_pixels==decode(updated['.png'].read_bytes()) and revised_pixels!=decode(sources['.png'].read_bytes())
revised_reel={l['sourceSample']:revised_assets[l['assetID']] for l in candidate['layers'] if 'sourceSample' in l}
assert revised_reel==frames
with (out/'README.txt').open('a') as f:
    f.write('''\n第 16 轮 · 跨机同名更新
从 02-Relinked 动画工程发送「登记跨机媒体」，手选 Originals 的三份真实原件。登记不更新画面或声音。
保存后换机，发送「刷新跨机媒体」并选择 Revision 下的三份同名文件，预演对比后确认。
也可以从工程列表的媒体管理进入这两项。新版背景红蓝色调交换，主轨与片段改为 659.25 Hz，
视频中的八张画面与先前完全一致；混音片段更新后需要在混音台重新应用。
05-Swapped 是换机更新后的自含工程，06-Swapped 是独立网页。04-Bound 仅含 JSON 映射，未打包声音。
如单独选择前台监看，已选择的多份文件可同时刷新，撤销或切出窗口到后台即停止。
不复制目录路径或设备授权。可区分选中文件的最短相对路径后缀（最多十六级），换机须自己重新选择。
''')
print('PASS L17 output: 61440 background pixels equal updated PNG; 8 video samples unchanged; 16000 new PCM16 values and all 4 portable mappings verified in archive, media bytes verified in HTML.')

# Compare the actual transferred project bytes with independently decoded
# PNGs and 16-bit PCM. In particular, the live update swaps the two known
# source digests, so matching changed files by content would fail this oracle.
try:
    from PIL import Image
except ImportError:
    Image=None
def png_rgb(blob):
    if Image is None: return decode(blob)
    with Image.open(io.BytesIO(blob)) as image:
        assert image.size==(320,192)
        return image.convert("RGB").tobytes()
def samples_of(blob):
    with wave.open(io.BytesIO(blob)) as wav:
        assert (wav.getnchannels(),wav.getsampwidth(),wav.getframerate(),wav.getnframes())==(1,2,16000,16000)
        return struct.unpack('<16000h',wav.readframes(16000))
def nested(pack_name,original=False,swapped=False):
    with zipfile.ZipFile(out/(pack_name+'.animuse-pack')) as pack:
        assert pack.testzip() is None
        body=pack.read('project.json')
        assert all(secret not in body for secret in [b'Shot-X',b'Shot-Y',b'Day.wav',b'Day.png',b'file://'])
        p=json.loads(body)
        layers=[p['layers'][0],p['layers'][-1]]
        master,clip=p['audio'],p['audioArrangement']['clips'][0]['source']
        by_id={asset['id']:base64.b64decode(asset['pngBase64']) for asset in p['assets']}
        tracks=[pack.read('audio/'+master['fileName'])]
        tracks.append(tracks[0] if master['fileName']==clip['fileName'] else pack.read('mixer/'+clip['fileName']))
        assert len(pack.namelist())==(2 if original else 3)
    assert not original or layers[0]['assetID']==layers[1]['assetID']
    ids=[]
    for index,shot in enumerate('XY'):
        version='YX'[index] if swapped else shot
        folder=out/'SameName'/('Initial' if original else 'Revised')/('Shot-'+version)
        plate=layers[index]
        voice=[master,clip][index]
        for entry,target in [(plate,'Background/Day.png'),(voice,'Sound/Day.wav')]:
            raw=(folder/target).read_bytes()
            route=digest(('Animuse/relative/v1:Shot-'+shot+'/'+target).encode())
            assert entry['portableLeaf']==route
            assert entry['externalMedia']==dict(sha256=digest(raw),bytes=len(raw))
            ids.append(route)
        published=png_rgb(by_id[plate['assetID']])
        assert len(published)==320*192*3
        assert published==png_rgb((folder/'Background/Day.png').read_bytes())
        frequency=440 if original else (659.25 if version=='X' else 880)
        expected=tuple(int(8000*math.sin(2*math.pi*frequency*i/16000)*math.sin(math.pi*i/16000)**2) for i in range(16000))
        assert samples_of(tracks[index])==expected==samples_of((folder/'Sound/Day.wav').read_bytes())
    assert len(set(ids))==4
    mix=p['audioArrangement']['clips'][0]
    return ids,[(l['id'],l['bounds'],l['anim']) for l in p['layers']],{k:v for k,v in mix.items() if k!='source'}
assert nested('07-DualBound',original=True)==nested('08-DualRevised')==nested('09-DualLive',swapped=True)
facts={'presentations':3,'media_per_project':4,'png_pixels_checked':3*2*320*192,
       'pcm16_samples_checked':3*2*16000,'decoder':'Pillow' if Image else 'ffmpeg',
       'routes_and_animation_equal':True,'independent_audio':'wave+analytic frequencies',
       'apple_sdk_run':False}
(out/'same-name-verification.json').write_text(json.dumps(facts,indent=2))
with (out/'README.txt').open('a') as f:
    f.write('''\n第 17 轮 · 同名同内容原件，分目录管理
07-DualBound 是登记后的工程。两张图最初相同，主音和混音片段也一样，但各自的来源不同。
输入「刷新跨机媒体」，从 SameName/Revised 分次添加 Shot-X 与 Shot-Y 下的两个 Day.png 与两个 Day.wav。
检查四个目标后才确认。08-DualRevised 是更新后的工程。09-DualLive 记录监看时交换两组原件内容后的结果。
若要从最初重新登记，选择 SameName/Initial 对应的四个原件，展开「指定同内容原件的目标」，
将 Matte 与主音轨指向 Shot-X、Other side 与混音片段指向 Shot-Y。媒体不上传给模型。
''')
print('PASS L17 OUTPUT: 3 archive stages, 368640 exact PNG pixels and 96000 analytically checked PCM16 samples; four route hashes, IDs, animation and mix edits retained.')
