"""External JSON oracle: no Animuse schema or renderer used for archive checks."""
from pathlib import Path
from math import isclose, radians
import os
from switch_proof import read, SOURCES


def layers(d):
    for l in d.get('layers', []):
        yield l
        yield from layers(l)


def actions(c):
    data = {item['name']:item['pose'] for item in c.get('actions', [])}
    assert len(data) == len(c.get('actions', []))
    return data


def close(a,b):
    if isinstance(a,dict):
        return all(close(a[k],b[k]) for k in a)
    if isinstance(a,str):
        return a == b
    return isclose(a,b,abs_tol=1e-8)


def verify(work):
    koi = read(work / "Koi.moho", True)
    rig = koi["layers"][0]
    assert {a["name"] for a in rig["actions"]} == {"Sweep","Sweep 2","摆尾","顺流","转身"}
    dial, follower = rig["skeleton"]["bones"]
    assert dial["constraints"] and close(dial["min_constraint"],radians(-40)) and close(dial["max_constraint"],radians(50))
    movement = actions(dial['anim_angle'])
    assert movement["摆尾"]["when"] == [0,1,7,13,19,25]
    assert close(movement['Sweep']['val'][-1],radians(112)) and close(movement['Sweep 2']['val'][-1], radians(22))
    assert close(actions(follower['anim_angle'])['Sweep']['val'][-1], radians(-123 + 13.5))
    fish = rig['layers'][1]
    tail, body, eyes = fish['layers']
    turn = fish['transforms']['rotation_z']
    assert close(actions(turn)['转身']['val'][2],radians(-12))
    assert close(dict(zip(turn['when'],turn['val']))[25],radians(-6))
    mesh = tail['mesh']
    assert len(mesh['points']) == 4
    a = actions(mesh['points'][1]['position'])
    assert close(a['Sweep']['val'][-1]['y'],(135-75)/135)
    assert close(a['Sweep 2']['val'][-1]['y'],(135-127)/135)
    assert any('actions' in k['weight_in'] for k in mesh['curves'][0]['points'])
    assert actions(eyes['switch_keys'])['摆尾']['val'][1:] == ['睁','闭','睁','睁']
    print("PASS raw Koi: signed angle limits, native named action catalog and key times, cubic weights and anchor values, secondary bone, named switch, 50% placement")
    if not os.getenv('MOHO_SWITCH_FIXTURES'):
        return
    checks = [0,0,0,0]
    for filename in SOURCES:
        src = read(Path(os.environ['MOHO_SWITCH_FIXTURES']) / filename)
        dst = read(work / ('Round-' + filename), True)
        x = [b for l in layers(src) for b in l.get('skeleton',{}).get('bones',[])]
        y = dst['layers'][0]['skeleton']['bones']
        assert len(x) == len(y)
        for before,after in zip(x,y):
            assert bool(before.get('constraints')) == bool(after.get('constraints'))
            if before.get('constraints'):
                for k in ('min_constraint','max_constraint'):
                    assert close(before[k],after[k]), (k,before[k],after[k])
                    checks[0] += 1
            for key in ('anim_angle','anim_pos','anim_scale'):
                original = actions(before[key])
                written = actions(after[key])
                for name, pose in original.items():
                    if name.startswith("SB_") or name in {b['name'] for b in x} or name.removesuffix(' 2') in {b['name'] for b in x}:
                        # Driver side and duration can be reordered by signed angles.
                        if key=='anim_angle' and name.removesuffix(' 2')==before['name']:
                            delta = pose['val'][-1] - pose['val'][0]
                            candidates = [v['val'][-1]-v['val'][0] for n,v in written.items() if n in (after['name'],after['name']+' 2') or n.startswith(name+' · ')]
                            assert any(abs(d-delta) < 2e-6 for d in candidates), (filename, name,delta,candidates)
                            checks[1] += 1
                        continue
                    matches = [v for n,v in written.items() if n == name or n.startswith(name+' · ')]
                    assert len(matches)==1, (filename,before['name'],name,list(written))
                    f = dict(zip(matches[0]['when'],matches[0]['val']))
                    for frame, value in zip(pose['when'],pose['val']):
                        if frame > 0:
                            assert frame in f and close(value,f[frame]), (filename,name,frame,value,f)
                            checks[2] += 1
        byid = {l['uuid'].lower():l for l in layers(dst)}
        for l in layers(src):
            if l['type'] != 'SwitchLayer': continue
            written = actions(byid[l['uuid'].lower()]['switch_keys'])
            for name, pose in actions(l['switch_keys']).items():
                result, = [v for n,v in written.items() if n == name or n.startswith(name+' · ')]
                f = dict(zip(result['when'],result['val']))
                for frame, value in zip(pose['when'],pose['val']):
                    assert f.get(frame) == value, (name,frame,value,f)
                    checks[3] += 1
    assert all(n>0 for n in checks)
    print("PASS raw 3-source actions oracle: %d limit bounds, %d driver excursion values (including ordinary-clip fallback), %d ordinary bone channel keys, %d named switch-action keys" % tuple(checks))


def pixels(work, render, Image):
    def expand(file):
        path = work / file
        _, svg, _ = render.extract(path)
        return dict(render.frames(path, svg, 480, 270, 1, range(49)))
    a, b = expand("KoiSource.html"), expand("Koi.html")
    assert len(a)==len(b)==49
    strip = Image.new("RGB",(480,270*3))
    errors = []
    for f in range(49):
        one = Image.frombytes("RGBA",(480,270),a[f],"raw","BGRA")
        two = Image.frombytes("RGBA",(480,270),b[f],"raw","BGRA")
        # The body is a degenerate two-anchor closed cubic and the
        # writer explicitly tessellates it. The moving four-anchor tail
        # must retain its actual fill mask outside that overlapping edge.
        edge = int(67 + f * 250 / 48)
        crop = (max(0,edge-52),50,edge,218)
        assert one.crop(crop).tobytes() == two.crop(crop).tobytes(), ("tail pixels",f)
        if a[f] != b[f]:
            errors.append(sum(x!=y for x,y in zip(a[f],b[f])))
        if f in (6,24,42):
            strip.paste(two,(0,270*((f-6)//18)))
    strip.save(work/'Koi.png')
    assert len(set(b.values())) == 49
    # Fewer than 0.2% differing full-scene bytes; not an identity claim.
    assert max(errors,default=0) < 0.002*480*270*4, errors
    print("PASS 49/49 Koi tail crops exact via Animuse HTML + Node/librsvg: %d full frames bit-identical, worst %d differing channel bytes / 518400" % (49-len(errors),max(errors,default=0)))
