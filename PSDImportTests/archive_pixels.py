"""Independent L19 source-removal oracle for pixels.py.
Only the existing PNG/SVG/HTML adapters are shared. The expected pictures
come from original Photoshop layer records, never another Animuse render.
"""
import base64
import io
import json
import zipfile

import numpy as np
from PIL import Image
from psd_tools import PSDImage


def check_archive(dest, here, still, runtime, straight, unpremul):
    cases = [('archiveBefore', 'rankB', 0), ('archiveBefore', 'rankPose', 1),
             ('archiveHidden', 'trim', 0), ('archiveHidden', 'trim', 1),
             ('archiveNative', 'trim', 0), ('archiveRestored', 'rankB', 0),
             ('archiveRestored', 'rankPose', 1), ('archivePixel', 'trimPixel', 0),
             ('archiveMixed', 'trimPlus', 0), ('archiveNext', 'trimPlus', 0),
             ('archiveParent', 'trimParent', 0), ('archiveReturn', 'rankB', 0)]
    report, pictures, projects = [], {}, {}
    for scene, version, seconds in cases:
        name = scene + ('-key' if seconds else '')
        original = PSDImage.open(here / 'Fixtures' / (version + '.psd'))
        reference = straight(original.composite(force=True, apply_icc=False))
        # Ignore no pixels. Independently mark the narrow antialiasing fringe
        # where psd-tools and Cairo use different curve coverage integrators.
        padded = np.pad(reference, ((1, 1), (1, 1), (0, 0)), mode='edge')
        patches = np.lib.stride_tricks.sliding_window_view(padded, (3, 3), axis=(0, 1))
        edge = np.ptp(patches, axis=(3, 4)).max(axis=2) > 2
        assert int(edge.sum()) < 5400
        svg, player = still(name), runtime(scene, seconds)
        assert np.abs(svg - player).max() <= 4, (scene, 'player differs from still')
        pictures[name] = svg
        for channel, actual in [('svg', svg), ('player', player)]:
            delta = np.abs(actual - reference)
            y, x = np.unravel_index(delta.max(axis=2).argmax(), edge.shape)
            entry = dict(test=name + '-' + channel, source=version, pixels=int(edge.size),
                         peak=int(delta.max()), interior_count=int((~edge).sum()),
                         beyond_rounding=float(np.maximum(0, delta-1).mean()),
                         interior_peak=int(delta[~edge].max()), mean=float(delta.mean()),
                         worst=[int(x), int(y)], actual=actual[y, x].tolist(),
                         expected=reference[y, x].tolist())
            report.append(entry)
            print(entry, flush=True)
            unpremul(actual).save(dest / (entry['test'] + '.png'))
        if not seconds:
            with zipfile.ZipFile(dest / (scene + '.animuse-pack')) as pack:
                assert pack.testzip() is None and pack.namelist() == ['project.json']
                raw = pack.read('project.json')
                assert b'PrivateArchive.psd' not in raw and b'file://' not in raw
                project = json.loads(raw)
                projects[scene] = project
                layers = project['layers']
                live = [l['psdBinding'] for l in layers if 'psdBinding' in l]
                assert len(set(l['id'] for l in layers)) == len(layers)
                assert [l['sourceIndex'] for l in live] == list(range(len(live)))
                assert all('record' in l and l['registration']['scale'] == 1 for l in live)
                assert not any('psdBinding' in l and 'psdArchive' in l for l in layers)
                assert len({l['batch'] for l in live}) == 1

    before = projects['archiveBefore']
    hidden = projects['archiveHidden']
    assert before['assets'] == hidden['assets'] and before['bones'] == hidden['bones']
    roots = [l for l in hidden['layers'] if l.get('psdArchive', {}).get('folder') == l['id']]
    assert len(roots) == 2 and all(not l['visible'] and l['kind'] == 'group' for l in roots)
    archived = {l['id']: l for l in hidden['layers'] if 'psdArchive' in l and l not in roots}
    assert len(archived) == 7
    retained = [l for l in hidden['layers'] if 'psdBinding' in l]
    assert len(retained) == 5
    by_id = {l['id']: l for l in before['layers']}
    for ident, item in archived.items():
        ignore = {'order', 'parentID', 'psdBinding', 'psdArchive'}
        assert {k: v for k, v in item.items() if k not in ignore} == {
            k: v for k, v in by_id[ident].items() if k not in ignore}
        assert item['psdArchive']['folder'] in {f['id'] for f in roots}
    art = next(l for l in archived.values() if l['name'] == '本地行星')
    mask = archived[art['maskLayerID']]
    assert [k['time'] for k in mask['pointAnimation']['keys']] == [0, 1]
    ribbon = next(l for l in archived.values() if l['name'] == 'Ribbon')
    assert ribbon['boundBoneIDs'] == [before['bones'][0]['id']]
    assert [k['time'] for k in ribbon['anim']['x']['keys']] == [0, 1]
    source = PSDImage.open(here / 'Fixtures' / 'rankB.psd')
    for layer, uid in [(ribbon, 303), (art, 302)]:
        texture = next(a for a in hidden['assets'] if a['id'] == layer['assetID'])
        image = Image.open(io.BytesIO(base64.b64decode(texture['pngBase64'])))
        original = next(l for l in source.descendants() if l.layer_id == uid)
        assert np.array_equal(np.asarray(image), np.asarray(original.topil()))

    def changed(a, b):
        return int((np.abs(pictures[a] - pictures[b]).max(axis=2) > 16).sum())

    for a, b in [('archiveBefore', 'archiveRestored'), ('archiveBefore-key', 'archiveRestored-key'),
                 ('archiveHidden', 'archiveNative'), ('archiveHidden', 'archiveHidden-key'),
                 ('archiveMixed', 'archiveNext'), ('archiveBefore', 'archiveReturn')]:
        assert np.array_equal(pictures[a], pictures[b]), ('pixel preservation', a, b)
    events = dict(hidden=changed('archiveBefore', 'archiveHidden'),
                  restored_motion=changed('archiveRestored', 'archiveRestored-key'),
                  monitored=changed('archiveHidden', 'archivePixel'),
                  added=changed('archivePixel', 'archiveMixed'),
                  parent=changed('archiveHidden', 'archiveParent'))
    assert min(events.values()) > 250, events
    (dest / 'archive-report.json').write_text(json.dumps(dict(checks=report, changes=events), indent=2) + '\n')
    # The unoccluded translucent panel differs by one 8-bit rounding step
    # across most of the canvas. Forbid >1 anywhere in flat regions; bound
    # the remaining antialiasing error over the entire image independently.
    assert all(r['interior_peak'] <= 1 and r['peak'] <= 24 and r['beyond_rounding'] < .08
               for r in report), 'archive pixel mismatch'
    print('PASS L19 ARCHIVE OUTPUT:', len(report), 'comparisons,',
          sum(row['pixels'] for row in report), 'pixels;', events)
