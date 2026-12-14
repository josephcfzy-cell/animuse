"""Blender import test, independent of Khronos validation and our CPU reader."""
import bpy, sys, json, math
from pathlib import Path
root = Path(sys.argv[-1])
expected = json.loads((root / "expected.json").read_text(encoding="utf-8"))
for file in ["rig", "art", "switch", "static", "robot-rig", "robot-stage"]:
    path = root / (file + ".glb")
    if not path.is_file():
        continue
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.render.fps = 30 if file.startswith("robot") else 24
    assert bpy.ops.import_scene.gltf(filepath=str(path)) == {'FINISHED'}
    meshes = [o for o in scene.objects if o.type == "MESH" and not o.name.startswith("Icosphere")]
    arms = [o for o in scene.objects if o.type == "ARMATURE"]
    assert meshes
    if file != "static":
        assert arms and bpy.data.actions, (file, arms)
        assert any(o.vertex_groups and any(m.type == 'ARMATURE' for m in o.modifiers) for o in meshes)
    if file in ("art", "switch", "static", "robot-stage"):
        assert bpy.data.images and all(i.size[0] > 0 for i in bpy.data.images)
    if file == "switch":
        for frame in (0, 11, 12, 24):
            scene.frame_set(frame)
            deps = bpy.context.evaluated_depsgraph_get()
            for obj in meshes:
                evaluated = obj.evaluated_get(deps)
                pts = [evaluated.matrix_world @ v.co for v in evaluated.data.vertices]
                assert ((pts[0] - pts[-1]).length > .01) == (obj.name == ("A" if frame < 12 else "B")), (frame, obj.name)
    if file in ("rig", "art"):
        for frame in [0, 6, 12, 24, 31, 48]:
            scene.frame_set(frame)
            deps = bpy.context.evaluated_depsgraph_get()
            for obj in meshes:
                result = obj.evaluated_get(deps)
                pts = [result.matrix_world @ v.co for v in result.data.vertices]
                if file == "rig":
                    pts = pts[::2]
                want = expected[frame][obj.name]
                assert len(pts) == len(want)
                # Blender Y-up glTF import rotates to Z-up.
                delta = max(math.dist((p.x,p.z), q) for p,q in zip(pts,want))
                assert delta < 0.0001, (file, frame, obj.name, delta, pts[0], want[0])
    print("PASS Blender", file, len(meshes), "meshes", len(arms), "armatures", len(bpy.data.actions), "actions")

