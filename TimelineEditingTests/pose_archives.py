#!/usr/bin/env python3
"""Independently reopen and inspect a real AI-edited T05 proof directory."""
import json
import math
from pathlib import Path
import sys
from zipfile import ZipFile


def check(root):
    if not __debug__:
        raise RuntimeError("Run without Python optimization flags.")
    states = {}
    for state in ('off', 'on', 'hold'):
        with ZipFile(root / (state + '.animuse-pack')) as archive:
            assert archive.namelist() == ['project.json'] and archive.testzip() is None
            p = json.loads(archive.read('project.json'))
        states[state] = p
        assert (p['duration'], p['fps'], p['canvasWidth'], p['canvasHeight']) == (2, 24, 320, 180)
        assert p.get('autoFreezePoses', False) is (state != 'off')
        assert [b['name'] for b in p['bones']] == ['演员', '左腿', '左臂', '旁观者']
        assert len(p['layers']) == 3
        assert [layer['boundBoneIDs'] for layer in p['layers']] == [[b['id']] for b in p['bones'][1:]]
        ids = set()
        for bone in p['bones']:
            for name in ('x', 'y', 'rotation', 'scaleX', 'scaleY'):
                keys = bone['anim'][name]['keys']
                if bone['name'] == '旁观者':
                    expected = []
                elif state == 'off':
                    expected = {('左腿', 'x'): [0, 20], ('左臂', 'y'): [0, 40]}.get((bone['name'], name), [])
                else:
                    expected = [0, 20, 40] if state == 'on' else [0, 20, 24, 33, 34, 40]
                assert len(keys) == len(expected), (state, bone['name'], name)
                for k, f in zip(keys, expected):
                    assert k['id'] not in ids
                    ids.add(k['id'])
                    assert math.isclose(k['time'], f / 24, abs_tol=1e-12)
                    value = 1 if name.startswith('scale') else 0
                    if bone['name'] == '左腿' and name == 'x':
                        value = min(40, f * 2)
                    elif bone['name'] == '左臂' and name == 'y':
                        value = -3 * max(0, (24 if f == 33 else f) - 20)
                    assert math.isclose(k['value'], value, abs_tol=1e-8), (state, bone['name'], name, f, k)
        assert len(ids) == dict(off=4, on=45, hold=90)[state]
        receipt = json.loads((root / (state + '.receipt.json')).read_text())
        assert receipt['state'] == 'committed_in_document' and not receipt['providerVerified']
        assert receipt['tools'] == dict(off=['pose_key', 'pose_key'], on=['auto_freeze', 'pose_key', 'pose_key'],
                                        hold=['pose_hold'])[state]
    for state in ('on', 'hold'):
        assert states[state]['layers'] == states['off']['layers']
        assert states[state]['bones'][3] == states['off']['bones'][3]
    for i in range(3):
        for channel, track in states['on']['bones'][i]['anim'].items():
            other = states['hold']['bones'][i]['anim'][channel]
            assert set(k['id'] for k in track['keys']) <= set(k['id'] for k in other['keys'])
    print('PASS T05 reopen: independent ZIP CRC + JSON, 3 actor packs, 4/45/90 unique authored keys; '
          'F20 anchor, F24..33 hold, F34 return, stable identities, spectator and artwork untouched.')
    print('PASS T05 AI receipts: auto_freeze + pose_key x2 and pose_hold committed on the requested actor; '
          'no provider verification claimed.')


if __name__ == '__main__':
    check(Path(sys.argv[1]))
