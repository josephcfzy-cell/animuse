"""Regenerate the independent Photoshop v1 fixture files (psd-tools 1.28, Pillow, numpy).
Artwork is built here; no Adobe files, linked files or external assets are used.
Only the reproducible binary specimens are needed for the routine Swift release gate.
"""
from pathlib import Path
import copy
from struct import pack, unpack_from
import numpy as np
from PIL import Image, ImageDraw
from psd_tools import PSDImage
from psd_tools.constants import Compression as C, BlendMode as Blend, Tag
from psd_tools.psd.layer_and_mask import MaskParameters

root=Path(__file__).parent / 'Fixtures'
root.mkdir(exist_ok=True)

def tagged(layer, number):
    layer.tagged_blocks.set_data(Tag.LAYER_ID, number)
    return layer

def create(revision):
    # The hidden registration plate has the exact 90%-fit bounds required
    # to preserve integer coordinates through the native import operation.
    new=revision=='revB'
    psd=PSDImage.new('RGBA',(160,100),(0,0,0,0))
    plate=tagged(psd.create_pixel_layer(Image.new('RGBA',(144,90),(69,113,154,255)),
                  name='Plate',left=8,top=5,compression=C.RLE),1)
    plate.visible=False
    g=tagged(psd.create_group(name='Lighthouse',opacity=223,blend_mode=Blend.MULTIPLY),10)
    # Newly created psd-tools 1.28 groups initially share the empty channel
    # list of the end record. A folder mask belongs to the start record only.
    g._bounding_channels=copy.deepcopy(g._bounding_channels)
    sky=Image.new('RGBA',(100,68),(72,142,211,123))
    skyDraw=ImageDraw.Draw(sky)
    skyDraw.ellipse((6,4,49,49),fill=(254,200,74,240))
    skyDraw.polygon([(0,59),(43,45),(61,58),(88,48),(99,58),(99,67),(0,67)],fill=(29,83,118,223))
    base=tagged(g.create_pixel_layer(sky,name='Sky-B' if new else 'Sky',
                 top=15,left=31 if revision=='moved' else 30,compression=C.ZIP_WITH_PREDICTION),11)
    m=Image.new('L',(94,63),0)
    md=ImageDraw.Draw(m)
    md.rounded_rectangle((0,0,93,62),radius=12,fill=151 if new else 201)
    md.rectangle((36,9,78,57),fill=255)
    base.create_mask(m,top=17,left=32,compression=C.ZIP)
    base.mask._data.background_color=0
    tower=Image.new('RGBA',(114,70),(0,0,0,0))
    d=ImageDraw.Draw(tower)
    d.rectangle((42,45,113,69),fill=(38,65,97,90))
    d.polygon([(60,61),(67,23),(79,23),(85,61)],fill=(255,242,220,255))
    red=(31,132,114,255) if new else (197,64,54,255)
    d.polygon([(65,33),(80,33),(81,40),(64,40)],fill=red)
    d.rectangle((66,18,79,24),fill=(50,70,98,255))
    d.rectangle((69,19,76,23),fill=(255,211,110,255))
    d.polygon([(62,18),(73,10),(84,18)],fill=red)
    d.polygon([(72,21),(113,6),(113,35)],fill=(255,225,134,162))
    clip=tagged(g.create_pixel_layer(tower,name='Tower',top=15,left=20,compression=C.RLE),12)
    clip.clipping=True
    wave=Image.new('RGBA',(100,15),(0,0,0,0))
    d=ImageDraw.Draw(wave)
    for x in range(0,100,12):
        d.arc((x,3,x+12,9),0,180,fill=(199,234,245,221),width=2)
    line=tagged(g.create_pixel_layer(wave,name='Wave',top=67,left=29,compression=C.RAW),13)
    line.clipping=True
    tab=Image.new('L',(19,41),0)
    ImageDraw.Draw(tab).rectangle((3,0,14,40),fill=175)
    g.create_mask(tab,left=114,top=19,compression=C.RLE)
    g.mask._data.background_color=255
    marker=tagged(psd.create_pixel_layer(Image.new('RGBA',(10,16),(248,193,31,97)),
           name='Swatch',top=23,left=12,compression=C.ZIP,opacity=188),21)
    marker.create_mask(Image.new('L',(6,6),0),top=26,left=14,compression=C.RAW)
    marker.mask._data.flags.mask_disabled=True
    if revision=='orphan': plate.clipping=True
    path=root/(revision+'.psd')
    psd._record.image_data.compression=C.RLE
    psd.save(path)
    opened=PSDImage.open(path)
    if revision!='orphan':
        assert opened[1][1].clipping and opened[1][2].clipping
        assert opened[1].mask.background_color==255 and opened[1][0].mask.background_color==0
        assert opened[2].mask.disabled
        assert opened[1][0].layer_id==11

def sixteen():
    # Unequal 16-bit sample bytes detect predictor implementations that
    # accidentally reconstruct independent low and high byte streams.
    p=PSDImage.new('RGBA',(48,32),(0,0,0,0),depth=16)
    values=np.arange(10*13*4,dtype=np.uint16).reshape((10,13,4))*np.uint16(811)
    art=tagged(p.create_pixel_layer_from_array(values,name='Glass',left=7,top=4,
                                              compression=C.ZIP_WITH_PREDICTION),91)
    art.create_mask_from_array(np.arange(7*5,dtype=np.uint16).reshape((7,5))*np.uint16(1889),
                               top=6,left=11,compression=C.ZIP_WITH_PREDICTION)
    art.mask._data.background_color=0
    art.mask._data.flags.parameters_applied=True
    art.mask._data.parameters=MaskParameters(user_mask_density=173)
    path=root/'depth16.psd'
    p._record.image_data.compression=C.RLE
    p.save(path)
    # Move the native layer table into the Photoshop high-depth Lr16 slot.
    # This is a real PSD layout, read back independently by psd-tools.
    data=path.read_bytes()
    def u32(k): return unpack_from('>I',data,k)[0]
    i=26
    for _ in range(2): i+=4+u32(i)
    end=i+4+u32(i)
    table=data[i+8:i+8+u32(i+4)]
    section=bytes(8)+b'8BIMLr16'+pack('>I',len(table))+table+bytes(-len(table)%4)
    path.write_bytes(data[:i]+pack('>I',len(section))+section+data[end:])
    doc=PSDImage.open(path)
    assert doc.depth==16 and doc[0].layer_id==91 and doc[0].mask._data.parameters.user_mask_density==173

if __name__=='__main__':
    for kind in ('revA','revB','moved','orphan'): create(kind)
    sixteen()
