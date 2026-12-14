"""Independent checks: official OpenEXR Python bindings + Pillow/LittleCMS.

    SEQUENCE_REFERENCE=1 bash SequenceColorTests/run.sh

Uses only local files. The input pattern is the BGRA8 readback fixture from
Checks.swift; the pixel-space conversions below derive their matrices from xy,
not the production writer's matrix coefficients.
"""
import io
import sys
from pathlib import Path
import zipfile
import tempfile
import numpy as np
import OpenEXR as exr
from PIL import Image, ImageCms

out = Path(sys.argv[2])

def generate():
    import reference_codecs
    reference_codecs.generate_plates(out)
    for name, codec in [('zip', exr.ZIP_COMPRESSION), ('zips', exr.ZIPS_COMPRESSION),
                        ('none', exr.NO_COMPRESSION), ('piz', exr.PIZ_COMPRESSION),
                        ('pxr24', exr.PXR24_COMPRESSION), ('b44', exr.B44_COMPRESSION),
                        ('nan', exr.ZIP_COMPRESSION), ('chromaticity', exr.ZIP_COMPRESSION)]:
        rgb = np.zeros((19, 21, 3), dtype=np.float32 if name not in ('none','b44') else np.float16)
        rgb[0, 0] = (2, 0.5, 0)
        rgb[-1, -1] = (0, 0.5, 1)
        if name == 'nan':
            rgb[0, 0, 0] = np.nan
        attrs = {'compression': codec, 'type': exr.scanlineimage}
        if name == 'chromaticity':
            attrs['colorInteropID'] = 'lin_ap1_scene'
            attrs['chromaticities'] = (0.64,0.33,0.30,0.60,0.15,0.06,0.3127,0.329)
        exr.File(attrs, {'RGB':rgb}).write(str(out / ('external-' + name + '.exr')))
    (out / 'external-malformed.exr').write_bytes((out / 'external-zip.exr').read_bytes()[:-9])

D65 = (.3127, .329)
D60 = (.32168, .33767)
spaces = {
    "linearSRGB": ((.64,.33),(.30,.60),(.15,.06), D65, 'lin_rec709_display'),
    "linearP3": ((.68,.32),(.265,.69),(.15,.06), D65, 'lin_p3d65_display'),
    "linearRec2020": ((.708,.292),(.17,.797),(.131,.046), D65, 'lin_rec2020_display'),
    "linearACEScg": ((.713,.293),(.165,.830),(.128,.044), D60, 'lin_ap1_scene'),
    "gammaSRGB": ((.64,.33),(.30,.60),(.15,.06), D65, 'srgb_rec709_display')
}

def xyz(xy):
    x,y = xy
    return np.array([x/y, 1, (1-x-y)/y])

def matrix(space):
    r,g,b,w,_ = spaces[space]
    primaries = np.stack([xyz(c) for c in (r,g,b)], axis=1)
    return primaries @ np.diag(np.linalg.solve(primaries, xyz(w)))

def transform(space, linear):
    m = np.array([[.8951,.2664,-.1614],[-.7502,1.7135,.0367],[.0389,-.0685,1.0296]])
    adapt = np.linalg.inv(m) @ np.diag((m @ xyz(spaces[space][3]))/(m @ xyz(D65))) @ m
    target = np.linalg.inv(matrix(space)) @ adapt @ matrix("linearSRGB")
    return linear @ target.T

def validate():
    source = np.fromfile(out/'readback.bgra', dtype=np.uint8).reshape(35, 31, 4)
    alpha = source[:,:,3:].astype(np.float64)/255
    straight = source[:,:,:3][:,:,::-1].astype(np.float64)/np.maximum(1,source[:,:,3:])
    linear = np.where(straight <= 0.04045, straight/12.92, ((straight+0.055)/1.055)**2.4)
    import reference_codecs
    reference_codecs.verify(out,spaces,straight,alpha,linear,transform)
    reference_codecs.verify_plates(out, transform)
    maxerr = {'half':0, 'float':0}
    for space in spaces:
        expected = np.concatenate(((straight if space=='gammaSRGB' else transform(space,linear))*alpha,alpha),axis=2)
        for bits in (False, True):
            uncompressed = None
            for zip_mode in (False,True):
                path = out / f'{space}-{str(bits).lower()}-{str(zip_mode).lower()}.exr'
                f = exr.File(str(path))
                h = f.header()
                pixels = f.channels()['RGBA'].pixels
                assert pixels.dtype == (np.float32 if bits else np.float16)
                assert h['compression'] == (exr.ZIP_COMPRESSION if zip_mode else exr.NO_COMPRESSION)
                assert h['framesPerSecond'] == 24
                assert h['colorInteropID'] == spaces[space][4]
                np.testing.assert_allclose(np.array(h['chromaticities']),np.array(spaces[space][:4]).flatten(),atol=1e-6)
                if hasattr(exr, 'checkColorMetadata'): assert exr.checkColorMetadata(h) == 0
                err = np.abs(pixels.astype(np.float64)-expected).max()
                assert err < (5e-7 if bits else 0.00025), (space,bits,err)
                kind = 'float' if bits else 'half'
                maxerr[kind] = max(float(err), maxerr[kind])
                if zip_mode:
                    assert np.array_equal(uncompressed,pixels)
                else:
                    uncompressed = pixels.copy()
    print(f"PASS OpenEXR {exr.__version__}: 20 files, 86,800 independently derived RGBA samples, ZIP bit-exact, max |Δ| {maxerr}")
    srgb = np.floor(straight * 255 + 0.5 + 1e-10).astype(np.uint8)
    for space in ['untagged','linearSRGB','linearP3','proxy']:
        im = Image.open(out/(space+'.png'))
        im.load()
        samples = np.asarray(im)
        assert np.array_equal(samples[:,:,3],source[:,:,3])
        values = samples[:,:,:3].astype(int)
        if space=='linearP3':
            icc = ImageCms.ImageCmsProfile(io.BytesIO(im.info['icc_profile']))
            assert 'Display P3' in ImageCms.getProfileName(icc)
            target = transform('linearP3',linear)
            expected = np.where(target<=.0031308,target*12.92,1.055*np.maximum(0,target)**(1/2.4)-.055)
            assert np.abs(values - np.rint(expected * 255)).max() <= 1
            output = ImageCms.profileToProfile(im,icc,ImageCms.createProfile('sRGB'),outputMode='RGBA')
            errors = np.abs(np.array(output)[:,:,:3].astype(int)-srgb)
            assert np.percentile(errors,99.0) <= 3 and errors.max() <= 10, (errors.max(),np.percentile(errors,99))
            print(f"PASS PNG P3: ICC recognized, independent transform ±1 byte; LittleCMS sRGB roundtrip 99th pctl {np.percentile(errors,99.0):.1f} code values")
        else:
            if space == 'untagged': assert not im.info
            else: assert im.info['srgb']==0
            assert np.abs(values-srgb).max() <= (1 if space=='proxy' else 0)
    with tempfile.TemporaryDirectory() as scratch:
        archives = list(out.glob('Animuse-*.zip'))
        assert archives
        for archive in archives:
            with zipfile.ZipFile(archive) as z:
                assert z.testzip() is None
                for name in z.namelist():
                    data = z.read(name)
                    if name.endswith('.exr'):
                        f = Path(scratch) / 'item.exr'
                        f.write_bytes(data)
                        assert exr.File(str(f)).channels()['RGBA'].pixels.shape == (64,64,4)
                    else:
                        im = Image.open(io.BytesIO(data)); im.load()
                        assert im.size == (64,64) and 'icc_profile' in im.info
    print('PASS PNG tagged/untagged and re-imported SDR proxy, ZIP CRC and every emitted frame decoded.')

if __name__=='__main__':
    {'generate':generate,'validate':validate}[sys.argv[1]]()
