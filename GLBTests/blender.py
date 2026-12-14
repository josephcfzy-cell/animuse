"""Blender import test, independent of Khronos validation and our CPU reader."""
import bpy, sys, json, math
from pathlib import Path
root = Path(sys.argv[-1])
fbx = "--fbx" in sys.argv
suffix = ".fbx" if fbx else ".glb"
coordinates = 0
peak = 0.0
expected = json.loads((root / "expected.json").read_text(encoding="utf-8"))
for file in ["rig", "art", "switch", "static", "robot-rig", "robot-stage"] + (["fractional"] if fbx else []):
    path = root / (file + suffix)
    if not path.is_file() and file == "robot-stage":
        continue
    assert path.is_file(), path
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.render.fps = 30 if file.startswith("robot") else 24
    if fbx:
        assert bpy.ops.import_scene.fbx(filepath=str(path), anim_offset=0, use_image_search=False) == {'FINISHED'}
    else:
        assert bpy.ops.import_scene.gltf(filepath=str(path)) == {'FINISHED'}
    meshes = [o for o in scene.objects if o.type == "MESH" and not o.name.startswith("Icosphere")]
    arms = [o for o in scene.objects if o.type == "ARMATURE"]
    assert meshes
    if file != "static":
        assert arms and bpy.data.actions, (file, arms)
        assert any(o.vertex_groups and any(m.type == 'ARMATURE' for m in o.modifiers) for o in meshes)
    if file in ("art", "switch", "static", "robot-stage"):
        assert bpy.data.images and all(i.size[0] > 0 for i in bpy.data.images)
        if fbx:
            assert all(i.packed_file for i in bpy.data.images)
            assert all(o.data.uv_layers and o.data.materials for o in meshes)
    if file == "fractional":
        assert abs(scene.render.fps / scene.render.fps_base - 24000 / 1001) < 0.0001
        # Check KTime in the actual FBX independently first. Blender 4.3's
        # import_fbx passes the integer scene.render.fps into its curve loader
        # (not fps/fps_base), expanding 48 frames to 48.048. Never change
        # the FBX to offset one reader's behaviour. Sample at its key times.
        from io_scene_fbx import parse_fbx
        tree, version = parse_fbx.parse(str(path))
        assert version == 7400
        objects = next(n for n in tree.elems if n.id == b"Objects")
        times = [t.props[0] for n in objects.elems if n.id == b"AnimationCurve"
                 for t in n.elems if t.id == b"KeyTime"]
        assert times and all(len(keys) == 49 for keys in times)
        for keys in times:
            for frame, tick in enumerate(keys):
                assert abs(tick - frame * 1001 * 46186158000 / 24000) <= 0.51
        last = max(action.frame_range[1] for action in bpy.data.actions)
        assert min(abs(last - 48), abs(last - 48.048)) < 0.0001, last
        print("FBX fractional: 49 verified KTime samples; Blender last imported frame:", last)
        for frame, x in enumerate(json.loads((root / "fractional.json").read_text())):
            at = frame * last / 48
            scene.frame_set(int(at), subframe=at - int(at))
            result = meshes[0].evaluated_get(bpy.context.evaluated_depsgraph_get())
            point = result.matrix_world @ result.data.vertices[0].co
            assert abs(point.x - x) < 0.0001, (frame, point, x)
            coordinates += 1
            peak = max(peak, abs(point.x - x))
    if file == "switch":
        for frame in (0, 11, 12, 24):
            scene.frame_set(frame)
            deps = bpy.context.evaluated_depsgraph_get()
            for obj in meshes:
                evaluated = obj.evaluated_get(deps)
                pts = [evaluated.matrix_world @ v.co for v in evaluated.data.vertices]
                assert ((pts[0] - pts[-1]).length > .01) == (obj.name == ("A" if frame < 12 else "B")), (frame, obj.name)
    if file in ("rig", "art"):
        if fbx:
            assert len(arms) == (1 if file == "rig" else 2)
            assert all(len(a.data.bones) == 4 for a in arms)
            assert any(a.data.bones.get("Finger") and a.data.bones["Finger"].parent.name == "Elbow" for a in arms)
        for frame in range(49):
            scene.frame_set(frame)
            deps = bpy.context.evaluated_depsgraph_get()
            for obj in meshes:
                result = obj.evaluated_get(deps)
                pts = [result.matrix_world @ v.co for v in result.data.vertices]
                if file == "rig":
                    pts = pts[::2]
                want = expected[frame][obj.name]
                assert len(pts) == len(want)
                # Blender Y-up import rotates to Z-up.
                delta = max(math.dist((p.x,p.z), q) for p,q in zip(pts,want))
                coordinates += len(pts)
                peak = max(peak, delta)
                assert delta < 0.0001, (file, frame, obj.name, delta, pts[0], want[0])
    print("PASS Blender", file, len(meshes), "meshes", len(arms), "armatures", len(bpy.data.actions), "actions")


print("PASS", suffix, coordinates, "vertex samples; max error", peak, "metres")
