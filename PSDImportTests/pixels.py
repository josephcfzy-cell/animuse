"""Check editable projects produced by the actual StudioMedia controller.

The expected pixels come from psd-tools compositing real layers with masks,
not from the embedded flattened preview. Both stand-alone SVG and Animuse's
HTML player are independently rasterized by librsvg/Cairo. Pixel comparison
uses premultiplied RGBA, since colors under zero alpha are not observable.
"""
from pathlib import Path
import sys, io, json, subprocess, base64, zipfile
import numpy as np
from PIL import Image
from psd_tools import PSDImage
here=Path(__file__).resolve().parent
sys.path.insert(0,str(here.parent/'Examples'/'Cinema'))
import render

dest=Path(sys.argv[1]).resolve()
W,H=160,100

def straight(im):
    v=np.array(im.convert('RGBA'),dtype=np.int32)
    v[:,:,:3]=(v[:,:,:3]*v[:,:,3:4]+127)//255
    return v

def premul(buf):
    return np.frombuffer(buf,dtype=np.uint8).reshape(H,W,4)[:,:,[2,1,0,3]].astype(np.int32)

def unpremul(v):
    a=v[:,:,3:4]
    out=v.copy()
    out[:,:,:3]=np.minimum(255,(out[:,:,:3]*255+a//2)//np.maximum(a,1))
    return Image.fromarray(out.astype(np.uint8))

def still(label):
    content=(dest/(label+'.svg')).read_text().replace("<defs>",'<g id="cam"/><defs>',1)
    render.setup(content,W,H)
    _,buffer=render.frame(json.dumps([0,{}]))
    return premul(buffer)

def runtime(label,seconds):
    file=dest/(label+'.html')
    _,svg,data=render.extract(file)
    frame=round(data["fps"]*seconds)
    row=subprocess.check_output(['node',str(render.HERE/'frames.cjs'),str(file),str(frame)])
    render.setup(svg,W,H)
    _,buf=render.frame(row)
    return premul(buf)

report=[]
def compare(label,actual,wanted,tolerance=3):
    delta=np.abs(actual-wanted)
    error=delta.max(axis=2)
    y,x=np.unravel_index(error.argmax(),error.shape)
    summary=dict(test=label,pixels=W*H,peak=int(error.max()),mean=float(delta.mean()),
                 over_tolerance=int((error>tolerance).sum()),tolerance=tolerance,
                 worst=[int(x),int(y)],actual=actual[y,x].tolist(),expected=wanted[y,x].tolist())
    report.append(summary);print(summary,flush=True)
    unpremul(actual).save(dest/(label+'.png'))

for label in ['revA','revB']:
    orig=PSDImage.open(here/'Fixtures'/(label+'.psd'))
    ref=straight(orig.composite(force=True,apply_icc=False))
    truth=still(label)
    compare(label+'-SVG',truth,ref)
    compare(label+'-player',runtime(label,0),ref)
    orig[0].visible=True
    reference=straight(orig.composite(force=True,apply_icc=False))
    compare(label+'-multiply',still(label+'-plate'),reference)
    with zipfile.ZipFile(dest/(label+'.animuse-pack')) as package:
        assert package.testzip() is None
        project=json.loads(package.read('project.json'))
        layers=project['layers']
        assets={a['id']:a for a in project['assets']}
        marker=next(layer for layer in layers if layer['name']=='Swatch')
        marker_png=base64.b64decode(assets[marker['assetID']]['pngBase64'])
        pixels=Image.open(io.BytesIO(marker_png))
        assert pixels.mode=='RGBA' and pixels.size==(10,16)
        assert np.all(np.asarray(pixels)==[248,193,31,97]),'RGBA incorrectly premultiplied'
        source=next(layer for layer in layers if layer['name'] in ('Tower','本地灯塔'))
        restored=Image.open(io.BytesIO(base64.b64decode(assets[source['assetID']]['pngBase64'])))
        assert np.array_equal(np.asarray(restored),np.asarray(orig[1][1].topil())), 'layer samples changed'
        assert 'psdBinding' in marker and 'sourceURL' not in json.dumps(project)
        assert package.namelist()==['project.json']
moved=still('revB-after-1s')
compare('revB-motion',runtime('revB',1),moved)
diff=np.max(np.abs(moved-still('revB')),axis=2)
n=int((diff>16).sum())
assert n>100,('lost animation after PSD refresh',n)
(dest/'pixel-report.json').write_text(json.dumps(dict(checks=report,animated_pixels=n),indent=2)+'\n')
assert all(row['over_tolerance']==0 for row in report), 'composite mismatch'
print('PASS:',len(report),'comparisons,',sum(item['pixels'] for item in report),'pixels; motion delta:',n)

# Closed Photoshop Béziers are sampled by two different area integrators
# (psd-tools scanline and Cairo). Compare full images AND enforce a strict
# interior check. Fringe classification is derived from the independent
# reference alpha alone, never from Animuse's output or its error map.
vector_results = []
vector_areas = {}
for version, export, t in [('vectorA', 'vectorA', 0), ('vectorB', 'vectorB', 0),
                           ('vectorChanged', 'vectorB', 1)]:
    original = PSDImage.open(here/'Fixtures'/(version+'.psd'))
    expected = straight(original.composite(force=True, apply_icc=False))
    alpha = expected[:, :, 3]
    neighborhoods = np.lib.stride_tricks.sliding_window_view(np.pad(alpha, 1), (3, 3))
    edge = np.ptp(neighborhoods, axis=(2, 3)) > 2
    expected_count = int((alpha > 110).sum())
    assert 4400 < expected_count < 8300 and edge.sum() < 2500
    svg_pixels = still(export + ('-key' if t else ''))
    player_pixels = runtime(export, t)
    vector_areas[version] = svg_pixels
    for source, actual in [('still', svg_pixels), ('player', player_pixels)]:
        label = version + '-' + source
        delta = np.abs(actual - expected)
        y, x = np.unravel_index(delta.max(axis=2).argmax(), alpha.shape)
        entry = dict(test=label, pixels=W*H, peak=int(delta.max()),
                     interior_count=int((~edge).sum()), interior_peak=int(delta[~edge].max()),
                     mean=float(delta.mean()), worst=[int(x), int(y)],
                     actual=actual[y, x].tolist(), expected=expected[y, x].tolist())
        vector_results.append(entry)
        print(entry, flush=True)
        unpremul(actual).save(dest/(label+'.png'))
    # Verify persistence of live paths; identical pixels from a flattened
    # composite, or a PNG containing the clip silhouette, are not sufficient.
    with zipfile.ZipFile(dest/(export+'.animuse-pack')) as archive:
        assert archive.testzip() is None and archive.namelist() == ['project.json']
        project = json.loads(archive.read('project.json'))
        masks = [layer for layer in project['layers'] if 'psd-vector-mask' in layer.get('tags', [])]
        assert len(masks) == 6 and all(l['kind'] == 'vector' and not l['visible']
                                      and 'assetID' not in l for l in masks)
        ref = next(layer for layer in masks if layer['name'] == 'Sky·矢量蒙版1')
        assert len(ref['art']['shapes'][0]['commands']) == 6
        if export == 'vectorB':
            assert [k['time'] for k in ref['pointAnimation']['keys']] == [0, 1]
        else:
            assert 'pointAnimation' not in ref
        assert 'sourceURL' not in json.dumps(project)
        layer = next(layer for layer in project['layers'] if layer['name'] == 'Orbit')
        asset = next(a for a in project['assets'] if a['id'] == layer['assetID'])
        png = Image.open(io.BytesIO(base64.b64decode(asset['pngBase64'])))
        assert np.array_equal(np.asarray(png), np.asarray(original[1].topil()))
    assert np.abs(svg_pixels-player_pixels).max() <= 4, 'player diverges from still mask'
changed = np.abs(vector_areas['vectorB'][:, :, 3] - vector_areas['vectorChanged'][:, :, 3])
moved_count = int((changed > 20).sum())
assert moved_count > 350, 'confirmed live contour key did not move pixels'
(dest/'vector-report.json').write_text(json.dumps(dict(checks=vector_results, moved=moved_count), indent=2)+'\n')
assert all(r['interior_peak'] <= 3 and r['peak'] <= 48 and r['mean'] < .6
           for r in vector_results), 'editable PSD contour mismatch'
print('PASS L19 OUTPUT:', len(vector_results), 'comparisons,',
      sum(r['pixels'] for r in vector_results), 'pixels; animated alpha pixels:', moved_count)

# Rebuild the reference from actual layer records. A front-to-back reorder
# can change RGB even on a fully opaque plate, so classify the AA fringe by
# *reference* RGB and alpha neighbors, independently of the output.
merge_results = []
merge_images = {}
merge_packs = {}
for version, project_name, seconds in [('rankA', 'rankA', 0), ('rankB', 'rankB', 0),
                                       ('rankC', 'rankC', 0), ('rankD', 'rankD', 0),
                                       ('rankPose', 'rankB', 1)]:
    original = PSDImage.open(here / 'Fixtures' / (version + '.psd'))
    reference = straight(original.composite(force=True, apply_icc=False))
    padded = np.pad(reference, ((1, 1), (1, 1), (0, 0)), mode='edge')
    patches = np.lib.stride_tricks.sliding_window_view(padded, (3, 3), axis=(0, 1))
    edge = np.ptp(patches, axis=(3, 4)).max(axis=2) > 2
    assert int(edge.sum()) < 5400
    svg = still(version)
    player = runtime(project_name, seconds)
    assert np.abs(svg - player).max() <= 4, 'player diverges from registered PSD still'
    merge_images[version] = svg
    for channel, scene in [('still', svg), ('player', player)]:
        delta = np.abs(scene - reference)
        y, x = np.unravel_index(delta.max(axis=2).argmax(), edge.shape)
        entry = dict(test=version + '-' + channel, pixels=W*H, peak=int(delta.max()),
                     interior_count=int((~edge).sum()), interior_peak=int(delta[~edge].max()),
                     mean=float(delta.mean()), worst=[int(x), int(y)],
                     actual=scene[y, x].tolist(), expected=reference[y, x].tolist())
        print(entry, flush=True)
        merge_results.append(entry)
        unpremul(scene).save(dest / (entry['test'] + '.png'))
    if not seconds:
        with zipfile.ZipFile(dest / (project_name + '.animuse-pack')) as archive:
            assert archive.testzip() is None and archive.namelist() == ['project.json']
            scene = json.loads(archive.read('project.json'))
            merge_packs[version] = scene
            assert 'PrivateOrder.psd' not in json.dumps(scene)
            layers = scene['layers']
            assert [layer['psdBinding']['sourceIndex'] for layer in layers] == list(range(len(layers)))
            assert all(layer['psdBinding']['registration']['scale'] == 1 for layer in layers)
            assert len(set(layer['psdBinding']['batch'] for layer in layers)) == 1
            assert len(layers) == (5 if version == 'rankA' else 12)
            panel = next(layer for layer in layers if layer['name'] == 'Panel')
            assert panel['boundBoneIDs'] == [scene['bones'][0]['id']]
            planet = next(layer for layer in layers if layer['name'] == '本地行星')
            mask = next(layer for layer in layers if layer['id'] == planet['maskLayerID'])
            assert len(mask['pointAnimation']['keys']) == 2
            # Verify that imported bytes still encode the *uncut* source
            # plane, not a baked image of the visible part of the mask.
            source = next(l for l in original.descendants() if l.layer_id == 302)
            texture = next(a for a in scene['assets'] if a['id'] == planet['assetID'])
            png = Image.open(io.BytesIO(base64.b64decode(texture['pngBase64'])))
            assert np.array_equal(np.asarray(png), np.asarray(source.topil()))

old = {l['name']: l['id'] for l in merge_packs['rankA']['layers']}
for name in ('rankB', 'rankC', 'rankD'):
    mapping = {l['name']: l['id'] for l in merge_packs[name]['layers']}
    assert all(mapping[k] == ident for k, ident in old.items())
assert merge_packs['rankB']['assets'] == merge_packs['rankC']['assets']
def visible_change(a, b):
    return int((np.abs(merge_images[a] - merge_images[b]).max(axis=2) > 16).sum())

merge_changes = dict(added=visible_change('rankA', 'rankB'),
                     reorder_only=visible_change('rankB', 'rankC'),
                     watched_pixels=visible_change('rankC', 'rankD'),
                     retained_animation=visible_change('rankB', 'rankPose'))
assert min(merge_changes.values()) > 250, merge_changes
(dest / 'merge-report.json').write_text(json.dumps(dict(checks=merge_results, changes=merge_changes), indent=2)+'\n')
assert all(row['interior_peak'] <= 3 and row['peak'] <= 48 and row['mean'] < .6
           for row in merge_results), 'layer order or registration diverged'
print('PASS L19 MERGE OUTPUT:', len(merge_results), 'comparisons,',
      sum(row['pixels'] for row in merge_results), 'pixels;', merge_changes)

from archive_pixels import check_archive
check_archive(dest, here, still, runtime, straight, unpremul)
