"""Source gates and an independent finite-plate alpha oracle. No Swift/Metal execution."""
import base64
import io
import re
import sys
from pathlib import Path

import numpy as np
from PIL import Image

root = Path(__file__).resolve().parents[1]


def read(file):
    return (root / file).read_text()


phrases = read("Animuse/AI/StudioDynamicsPhrases.swift")
tail = phrases.split('match("蒙版胶片" + target + target + #"', 1)[1].split('"#', 1)[0]
for angle in range(-2, 722):
    for axis in ("正常", "镜像", "水平镜像", "垂直镜像", "双轴镜像"):
        for suffix in ("度", "°"):
            m = re.fullmatch(tail, f" 旋转{angle}{suffix} {axis}")
            assert bool(m) == (0 <= angle <= 359)
            if m:
                assert m.groups() == (str(angle), axis)
for bad in ("1.5", "035", "0x23", "+90", "nan", "1e2", "3 4", "９０"):
    assert not re.fullmatch(tail, f" 旋转{bad}度 正常")
assert not re.fullmatch(tail, " 旋转37度")
project = read("Animuse/Core/Project.swift")
assert "static let rotations = 0...359" in project
assert "Int(exactly:layer.anim.rotation.defaultValue)" in project
assert "layer.anim.rotation == Track(defaultValue:Double(degrees))" in project
args = read("Animuse/AI/StudioDynamicsArguments.swift")
assert "Int(exactly:a.rotate)" in args and "PupilPlateRegistration.rotations.contains(angle)" in args
assert 'rotate required integer 0...359' in read('Animuse/AI/StudioDynamics.swift')
stage = read("Animuse/App/StudioToolSession.swift")
for check in ('item["plate_degrees"] as? Int == Int(exactly:action.rotate)',
              'item["plate_mirrored"] as? Bool == reflection.xReversed',
              'item["plate_mirrored_y"] as? Bool == reflection.yReversed', "if residual <= 1e-8"):
    assert check in stage
ui = read("Animuse/UI/MaskStackMenu.swift")
for check in ("value:degrees,in:angles", "plateRotationSlider.", "registrations.isEmpty && offsets.isEmpty && !hide",
              "registrations.removeAll(); offsets.removeAll()", "registrations[row.source] = nil; offsets[row.source] = nil"):
    assert check in ui
renderer = read("Animuse/Render/Renderer.swift")
shader = read("Animuse/Render/Shaders.metal")
assert "screenSample:SIMD4(0,finitePlate ? 1 : 0,0,0)" in renderer
assert "sd.sAddressMode = .clampToEdge" in renderer and "sd.tAddressMode = .clampToEdge" in renderer
assert "m.screenSample.y > 0.5f" in shader and "min(uv,1.0f-uv) * size + 0.5f" in shader
assert "saturate(uv)).a * valid.x * valid.y * m.settings.w" in shader
assert shader.index("max(a, stencilAlpha(p,m,image,smp))") < shader.index("1.0f - a : a) * m.settings.z")

# Extract the actual asymmetrical, non-transparent-at-the-edge test PNG.
fixture = read("NativeTests/ProjectedMatteAcceptanceTests.swift").split("enum PupilPNGFixture {")[1]
encoded = re.search(r'let pigment = "([^"]+)"', fixture)[1]
ink = np.asarray(Image.open(io.BytesIO(base64.b64decode(encoded))), float)[:, :, 3] / 255
h, w = ink.shape
assert (w, h) == (48, 40) and ink[-1].max() > 0
delta = np.array([w, h])[:, None, None] / 2
# Probe the complete silhouette and off-frame samples; two eyes, two lens
# rays, fractional motion. Reference inverts a general signed 2x2 matrix.
world = np.indices((86, 90), dtype=float)[::-1] + .5
peak = lost = reverse = axis = 0.
samples = 0


def bilinear(xy, clamp):
    uv = xy - .5
    i, j = np.floor(uv).astype(int)
    du, dv = uv[0] - i, uv[1] - j
    result = np.zeros_like(du)
    for dx, wx in [(0, 1-du), (1, du)]:
        for dy, wy in [(0, 1-dv), (1, dv)]:
            a, b = i+dx, j+dy
            ok = (0 <= a) & (a < w) & (0 <= b) & (b < h)
            texel = ink[np.clip(b, 0, h-1), np.clip(a, 0, w-1)]
            result += wx*wy*(texel if clamp else np.where(ok, texel, 0))
    return result


def grow(alpha):
    return np.maximum.reduce([alpha[y:y+84, x:x+88] for x in range(3) for y in range(3)])


def cairo_plate(basis, center):
    # Optional independent host probe only. Use installed libraries and
    # the fixture, never the app or an already compiled test binary.
    import ctypes as ct
    class Viewport(ct.Structure):
        _fields_ = [(k, ct.c_double) for k in ("x", "y", "w", "h")]

    def fn(lib, name, out, *args):
        f = getattr(lib, name)
        f.restype, f.argtypes = out, args
        return f

    rsvg, cairo = ct.CDLL("librsvg-2.so.2"), ct.CDLL("libcairo.so.2")
    ptr, integer = ct.c_void_p, ct.c_int
    surface = fn(cairo, "cairo_image_surface_create_for_data", ptr, ptr, integer, integer, integer, integer)
    make = fn(cairo, "cairo_create", ptr, ptr)
    handle = fn(rsvg, "rsvg_handle_new_from_data", ptr, ct.c_char_p, ct.c_size_t, ptr)
    draw = fn(rsvg, "rsvg_handle_render_document", integer, ptr, ptr, ct.POINTER(Viewport), ptr)
    x, y = center - basis @ np.array([43, 48])
    a, b, c, d = basis.T.ravel()
    body = (f'<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" '
            f'width="90" height="86"><g transform="matrix({a},{b},{c},{d},{x},{y})">'
            f'<image x="19" y="28" width="48" height="40" preserveAspectRatio="none" '
            f'xlink:href="data:image/png;base64,{encoded}"/></g></svg>').encode()
    pixels = np.zeros((86, 90, 4), dtype=np.uint8)
    buf = surface(pixels.ctypes.data, 0, 90, 86, 360)
    assert buf
    cr = make(buf)
    src = handle(body, len(body), None)
    try:
        assert cr and src and draw(src, cr, ct.byref(Viewport(0, 0, 90, 86)), None)
        fn(cairo, "cairo_surface_flush", None, ptr)(buf)
    finally:
        if src:
            fn(rsvg, "g_object_unref", None, ptr)(src)
        if cr:
            fn(cairo, "cairo_destroy", None, ptr)(cr)
        fn(cairo, "cairo_surface_destroy", None, ptr)(buf)
    return pixels[:, :, 3] / 255


cairo_peak = 0.
for angle, mx, my in ((37, -1, 1), (45, 1, 1), (131, -1, -1), (359, 1, -1)):
    theta = np.deg2rad(angle)
    c, s = np.cos(theta), np.sin(theta)
    rot = np.array([[c, -s], [s, c]])
    signed = np.diag([mx, my])
    for eye in (-1, 1):
        for ray in ((.32, -.20), (-.24, .17)):
            center = np.array([43 + 3.5 + eye*.19 + ray[0], 48 - 1.75 + ray[1]])
            points = (world - center[:, None, None]).reshape(2, -1)

            def projected(inverse):
                return (inverse @ points).reshape(world.shape) + delta

            ref = bilinear(projected(np.linalg.inv(rot @ signed)), False)
            local = projected(signed @ rot.T)
            clamped = bilinear(local, True)
            # The actual Metal formula is a separable correction to clamp-to-edge.
            valid = np.clip(np.minimum(local, 2*delta-local) + .5, 0, 1)
            sampled = clamped * valid.prod(axis=0)
            old = clamped * ((local >= 0) & (local <= 2*delta)).all(axis=0)
            wrong = bilinear(projected(rot.T @ signed), False)
            peak = max(peak, abs(sampled-ref).max())
            lost = max(lost, abs(grow(old)-grow(ref)).max())
            axis = max(axis, abs(grow(wrong)-grow(ref)).max())
            reverse = max(reverse, abs(grow(1-ref)-(1-grow(ref))).max())
            if "--cairo" in sys.argv:
                host = cairo_plate(rot @ signed, center)
                cairo_peak = max(cairo_peak, abs(host-ref).max(), abs(grow(host)-grow(ref)).max())
            samples += ref.size
assert peak < 1e-12 and min(lost, axis, reverse) > .1, (peak, lost, axis, reverse)
print(f"PASS source gates; {samples} independent alpha samples, peak {peak:.3g}; "
      f"old border {lost:.3f}, wrong axis {axis:.3f}, early inversion {reverse:.3f}. No native runtime.")
if "--cairo" in sys.argv:
    assert 255*cairo_peak < 5, cairo_peak
    print(f"PASS preinstalled librsvg/Cairo on fixture only: {samples} alpha samples, peak {255*cairo_peak:.3f}/255.")
