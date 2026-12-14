"""Independent missing/renamed/reparented source revisions for L19.
Generate after merge_fixtures.py, with psd-tools 1.28 and Pillow.
No Animuse code, flattened image or project archive is read by this script.
"""
from PIL import Image
from psd_tools import PSDImage
from psd_tools.constants import Compression, BlendMode, Tag
from vector_fixtures import ROOT, masked, ellipse


def document(version):
    doc = PSDImage.open(ROOT / ('rankD.psd' if version in ('trimPixel', 'trimPlus') else 'rankB.psd'))
    stage = doc[1]
    if version == 'trimParent':
        doc.remove(doc[2])
        doc.remove(stage)
        return doc
    if version in ('trimNamedA', 'trimNamedB', 'trimNamedBad'):
        for layer in doc.descendants():
            if Tag.LAYER_ID in layer.tagged_blocks:
                del layer.tagged_blocks[Tag.LAYER_ID]
        if version == 'trimNamedA':
            return doc
    ribbon = next(layer for layer in stage if layer.name == 'Ribbon')
    signal = next(layer for layer in stage if layer.layer_id == 302 or layer.name == 'SignalPlus')
    stage.remove(ribbon)
    stage.remove(signal)
    doc.remove(doc[2])  # a masked nested group containing a masked raster
    arc = stage[1]
    assert arc.name == 'Arc'
    if version == 'trimMove':
        doc.append(ribbon)
    if version == 'trimGeometry':
        arc.left += 3
    if version == 'trimPath':
        masked(arc, 304, [ellipse(29, 27, 7, 7, dx=-4)])
    if version == 'trimDuplicate':
        arc.tagged_blocks.set_data(Tag.LAYER_ID, 301)
    if version == 'trimEmpty':
        doc.create_group(name='Blank', blend_mode=BlendMode.NORMAL)
    if version == 'trimNamedBad':
        arc.name = 'MovedArc'
    if version == 'trimPlus':
        new = stage.create_pixel_layer(Image.new('RGBA', (24, 26), (233, 123, 61, 252)),
                                       left=110, top=47, name='Sun', compression=Compression.RLE)
        new.tagged_blocks.set_data(Tag.LAYER_ID, 311)
        stage.remove(arc)
        stage.append(arc)
    return doc


if __name__ == '__main__':
    for revision in ('trim', 'trimPixel', 'trimPlus', 'trimParent', 'trimMove', 'trimGeometry',
                     'trimPath', 'trimDuplicate', 'trimEmpty', 'trimNamedA', 'trimNamedB', 'trimNamedBad'):
        doc = document(revision)
        target = ROOT / (revision + '.psd')
        doc.save(target)
        reopened = PSDImage.open(target)
        assert len(list(reopened.descendants())) == len(list(doc.descendants()))
        if revision.startswith('trimNamed'):
            assert all(l.layer_id == -1 for l in reopened.descendants())
        print(revision, [l.layer_id for l in reopened.descendants()])
