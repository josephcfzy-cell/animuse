"""Independent OpenEXR implementation and raw 16-bit PNG samples.

The test writes no image via a platform renderer. It compares the real Swift
codec output against the ASWF library's encoding of the SAME uncompressed
sample planes, including B44 endpoint rounding and PXR24 FLOAT mantissas.
"""
from pathlib import Path
import io
import tempfile
import struct
import zlib
from PIL import Image, ImageCms
import OpenEXR as exr
import numpy as np

def verify(out: Path, spaces, straight, alpha, linear, transform):
    codecs = {'zips':exr.ZIPS_COMPRESSION, 'piz':exr.PIZ_COMPRESSION,
              'pxr24':exr.PXR24_COMPRESSION, 'b44':exr.B44_COMPRESSION}
    counts = {k:0 for k in codecs}
    with tempfile.TemporaryDirectory() as temp:
        ref = Path(temp) / 'ref.exr'
        for space in spaces:
            for bits in [False, True]:
                base = f'{space}-{str(bits).lower()}-'
                original = exr.File(str(out/(base+'false.exr'))).channels()['RGBA'].pixels.copy()
                for k, codec in codecs.items():
                    f = exr.File(str(out/(base+k+'.exr')))
                    actual = f.channels()['RGBA'].pixels.copy()
                    assert actual.shape == original.shape and actual.dtype == original.dtype
                    assert f.header()['compression'] == codec and f.header()['framesPerSecond'] == 24
                    assert f.header()['colorInteropID'] == spaces[space][4]
                    if hasattr(exr, 'checkColorMetadata'): assert exr.checkColorMetadata(f.header()) == 0
                    # Encode the uncompressed input using ASWF (not Animuse)
                    # to get an oracle for each lossy codec.
                    exr.File({'compression':codec, 'type':exr.scanlineimage}, {'RGBA':original}).write(str(ref))
                    expect = exr.File(str(ref)).channels()['RGBA'].pixels.copy()
                    np.testing.assert_array_equal(actual, expect, err_msg=base+k)
                    if k not in ('pxr24','b44') or (k == 'pxr24' and not bits) or (k == 'b44' and bits):
                        np.testing.assert_array_equal(actual, original, err_msg=base+k)
                    counts[k] += actual.size
    print(f"PASS ASWF OpenEXR {exr.__version__}: 40 additional files match reference encoders sample-for-sample, RGBA sample counts {counts}")
    yy,xx = np.indices((73,257))
    grid = np.stack([yy, np.zeros_like(yy), xx//16], axis=2) / 255.
    grid = np.where(grid <= 0.04045, grid/12.92, ((grid+0.055)/1.055)**2.4)
    for bits in [False,True]:
        p = out/f'grid-{str(bits).lower()}-piz.exr'
        actual = exr.File(str(p)).channels()['RGBA'].pixels.astype(np.float64)
        assert np.max(np.abs(actual[:,:,:3]-grid)) < (5e-7 if bits else 0.00025)
        assert np.all(actual[:,:,3] == 1)
        assert p.stat().st_size < 73*257*(16 if bits else 8)//2
    print("PASS PIZ compressed 257×73 odd geometry and partial final block, independent numeric grid")
    for space in ['untagged','linearSRGB','linearP3']:
        f = out / f'{space}-16.png'
        im = Image.open(f)
        im.load()
        if space == 'linearP3':
            profile = ImageCms.ImageCmsProfile(io.BytesIO(im.info['icc_profile']))
            assert 'Display P3' in ImageCms.getProfileName(profile)
            target = transform('linearP3',linear)
            expect = np.where(target<=.0031308,target*12.92,1.055*np.maximum(0,target)**(1/2.4)-.055)
        else:
            expect = straight
            if space == 'untagged': assert not im.info
            else: assert im.info['srgb'] == 0
        # Pillow's RGBA loader quantizes to 8-bit; verify 16-bit samples
        # directly against the independent matrix using original IDAT data.
        data = f.read_bytes()
        assert data[24:26] == bytes([16,6])
        pos, compressed = 8, b''
        while pos < len(data):
            n,kind = struct.unpack_from('>I4s',data,pos)
            assert zlib.crc32(data[pos+4:pos+n+8]) == struct.unpack_from('>I',data,pos+n+8)[0]
            if kind == b'IDAT': compressed += data[pos+8:pos+n+8]
            pos += n+12
        rows = np.frombuffer(zlib.decompress(compressed),dtype=np.uint8).reshape((im.height,im.width*8+1))
        assert np.all(rows[:,0] == 2)
        raw = rows[:,1:].cumsum(axis=0,dtype=np.uint8)
        code = np.frombuffer(raw.tobytes(),dtype='>u2').reshape((im.height,im.width,4)).astype(int)
        np.testing.assert_array_equal(code[:,:,3:],np.rint(alpha*65535))
        diff = np.abs(code[:,:,:3] - np.floor(expect*65535+0.5+1e-10))
        assert diff.max() <= (1 if space == 'linearP3' else 0), (space,diff.max())
        assert np.any(code[:,:,:3] % 257 != 0)
    print("PASS PNG16: 3 profiles, CRC, straight alpha and all 13,020 uint16 samples; exact sRGB and untagged, P3 ±1 code")

def generate_plates(out: Path):
    y,x = np.indices((37,113))
    base = np.array([4.250013, -0.125009, 0.22, 0.5],dtype=np.float32)
    rgba = np.broadcast_to(base,(37,113,4)).copy()
    rgba[:,:,0] += ((x // 3) % 8) * 0.025
    rgba[:,:,1] -= ((y // 2) % 4) * 0.01
    rgba[0,0] = [2.25,-0.125,0.25,0.0] # additive light with no coverage
    header = {'compression':exr.PIZ_COMPRESSION, 'type':exr.scanlineimage, 'colorInteropID':'lin_rec709_scene'}
    exr.File(header,{'RGBA':rgba}).write(str(out/'external-scene.exr'))
    for name,codec in [('piz',exr.PIZ_COMPRESSION),('pxr24',exr.PXR24_COMPRESSION),('b44',exr.B44_COMPRESSION)]:
        channels = {'R':rgba[:,:,0].copy(), 'G':rgba[:,:,1].astype(np.float16), 'B':rgba[:,:,2].astype(np.float16),
                    'A':np.full((37,113),0.5,dtype=np.float32)}
        exr.File(dict(header,compression=codec),channels).write(str(out/f'external-mixed-{name}.exr'))

def verify_plates(out: Path, transform):
    from fractions import Fraction
    source = exr.File(str(out/'external-scene.exr')).channels()['RGBA'].pixels
    for name in ['piz','pxr24','b44']:
        original = exr.File(str(out/f'external-mixed-{name}.exr'), separate_channels=True).channels()
        expected = np.stack([original[c].pixels.astype(np.float32) for c in 'RGBA'],axis=2)
        actual = np.fromfile(out/f'mixed-{name}.f32',dtype='<f4').reshape(source.shape)
        np.testing.assert_array_equal(actual,expected)
    print('PASS external mixed FLOAT/HALF PIZ, PXR24 & B44 → Swift decoder: all 50,172 channels bit-exact')
    for i in range(3):
        f = exr.File(str(out/f'composite-{i}.exr'))
        h = f.header()
        assert h['colorInteropID'] == 'lin_rec709_scene'
        assert h['framesPerSecond'] == Fraction(24000,1001)
        assert h['compression'] == exr.PIZ_COMPRESSION
        actual = f.channels()['RGBA'].pixels
        assert actual.dtype == np.float32
        if i == 0:
            np.testing.assert_array_equal(actual, source)
            assert actual[0,0,0] > 2 and actual[0,0,1] < 0 and actual[0,0,3] == 0
        elif i == 1:
            a = 128/255
            straight = np.array([1.0,0.5,0.25])
            foreground = ((straight+0.055)/1.055)**2.4
            expected = np.append(foreground*a,a) + source.astype(float)*(1-a)
            np.testing.assert_allclose(actual,expected,rtol=1e-6,atol=1e-7)
            assert actual[:,:,0].max() > 2
        else:
            np.testing.assert_array_equal(actual,np.broadcast_to([0,1,0,1],actual.shape))
    for name in ['linearP3','linearRec2020','linearACEScg']:
        f = exr.File(str(out / f'composite-{name}.exr'))
        assert exr.checkColorMetadata(f.header()) == 0
        pix = f.channels()['RGBA'].pixels
        np.testing.assert_allclose(pix[:,:,:3],transform(name,source[:,:,:3]),rtol=1e-5,atol=1e-6)
        np.testing.assert_array_equal(pix[:,:,3],source[:,:,3])
    print('PASS scene-linear EXR plate at 24000/1001: zero coverage preserves negative RGB and superwhite exactly; half & opaque source-over; P3/Rec.2020/AP1 independently verified')
