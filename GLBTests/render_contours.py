"""Optional Blender Cycles CPU proof. No screen, GPU, or Pillow required."""
import math
import statistics
import sys
import tempfile
from pathlib import Path

import bpy

sys.path.insert(0, str(Path(__file__).resolve().parent))
sys.dont_write_bytecode = True
from contour import CASES, pixels, reference

root = Path(sys.argv[-1])
file = "mouth-actions"
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.render.fps = 24
assert bpy.ops.import_scene.gltf(filepath=str(root / (file + ".glb"))) == {"FINISHED"}

# Blender's front view looks along +Y. Frame exactly 400x240 design pixels
# from a two-metre wide orthographic lens. No lights or imported cameras.
camera = bpy.data.cameras.new("Orthographic")
camera.type = 'ORTHO'
camera.ortho_scale = 2
obj = bpy.data.objects.new("Orthographic", camera)
scene.collection.objects.link(obj)
obj.location = (0, -2, 0)
obj.rotation_euler = (math.pi/2, 0, 0)
scene.camera = obj
scene.render.resolution_x = 400
scene.render.resolution_y = 240
scene.render.resolution_percentage = 100
scene.render.film_transparent = True
scene.render.dither_intensity = 0
scene.render.engine = 'CYCLES'
scene.cycles.device = 'CPU'
scene.cycles.samples = 32
scene.cycles.use_denoising = False
scene.view_settings.view_transform = 'Standard'
scene.render.image_settings.file_format = 'PNG'
scene.render.image_settings.color_mode = 'RGBA'
scene.render.image_settings.color_depth = '8'

lip = scene.objects['Lip']
count = peak = 0
want = (192, 68, 136, 153)
with tempfile.TemporaryDirectory() as out:
    for label, duration in CASES[file].items():
        for owner in (lip, lip.data.shape_keys):
            ad = owner.animation_data
            ad.use_nla = False
            ad.action = ad.nla_tracks[label].strips[0].action
        last = round(duration * scene.render.fps)
        for frame in (0, last // 2, last):
            scene.frame_set(frame)
            path = str(Path(out) / f"sample-{count}.png")
            scene.render.filepath = path
            bpy.ops.render.render(write_still=True)
            # Read the actual PNG, not the evaluated vertices from the scene.
            image = bpy.data.images.load(path, check_existing=False)
            assert tuple(image.size) == (400, 240)
            image.colorspace_settings.name = 'Non-Color'
            rgba = image.pixels[:]
            bpy.data.images.remove(image)
            curve = reference(file, label, frame / 24)
            mask = pixels([[curve(top, i/512) for top in (True, False) for i in range(512)]])
            # Row 0 in Blender is the bottom. Use half the nominal alpha.
            actual = {(i % 400, 239 - i // 400) for i, a in enumerate(rgba[3::4]) if a >= .3}
            difference = len(mask ^ actual) / len(mask)
            assert difference < .018, (label, frame, difference)
            color = tuple(round(255 * statistics.median(rgba[4*((239-y)*400+x)+k] for x,y in mask))
                          for k in range(4))
            assert all(abs(a-b) <= 1 for a,b in zip(color,want)), (label, frame, color)
            print("GLB render:", label, frame, "RGBA", color, "coverage error", difference)
            peak = max(peak,difference)
            count += 1
print(f"PASS Blender Cycles GLB: {count} rendered frames, peak binary coverage difference {peak:.4%}, RGBA checked")

from contour import STACK_FILE, STACK_CLIPS, PAINT, painted_reference

# Reuse only the unbiased camera and render setup. The three fills must
# stack correctly through Blender's actual depth buffer on imported data.
bpy.data.objects.remove(lip, do_unlink=True)
assert bpy.ops.import_scene.gltf(filepath=str(root / (STACK_FILE+".glb"))) == {"FINISHED"}
obj = scene.objects["Window"]
count = peak = 0
with tempfile.TemporaryDirectory() as out:
    for label, duration in STACK_CLIPS.items():
        for owner in (obj, obj.data.shape_keys):
            ad = owner.animation_data
            ad.use_nla = False
            ad.action = ad.nla_tracks[label].strips[0].action
        last = round(duration*scene.render.fps)
        for frame in (0,last//2,last):
            scene.frame_set(frame)
            path = str(Path(out) / f"paint-{count}.png")
            scene.render.filepath = path
            bpy.ops.render.render(write_still=True)
            image = bpy.data.images.load(path, check_existing=False)
            assert tuple(image.size) == (400,240)
            image.colorspace_settings.name = 'Non-Color'
            rgba = image.pixels[:]
            bpy.data.images.remove(image)
            expected = painted_reference(label,frame/24)
            seen = {}
            for i,a in enumerate(rgba[3::4]):
                if a >= .5:
                    rgb = tuple(round(v*255) for v in rgba[4*i:4*i+3])
                    seen[(i%400,239-i//400)] = min(PAINT,key=lambda c:math.dist(c,rgb))
            diff = sum(expected.get(xy) != seen.get(xy) for xy in expected.keys() | seen.keys())/len(expected)
            assert diff < .02, (label, frame, diff)
            for swatch in PAINT:
                inner = [(x,y) for (x,y),c in expected.items() if c == swatch and
                         all(expected.get((x+dx,y+dy)) == c for dx,dy in ((1,0),(-1,0),(0,1),(0,-1)))]
                assert len(inner) > 15
                rgb = tuple(round(255 * statistics.median(rgba[4*((239-y)*400+x)+k] for x,y in inner))
                            for k in range(3))
                assert rgb == swatch, (label,frame,swatch,rgb)
            print("GLB paint stack:", label, frame, "disagreement", diff)
            peak = max(peak,diff)
            count += 1
print(f"PASS Blender Cycles GLB layered paint: {count} renders, {peak:.4%} max colored coverage difference")
