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
# Select the imported named actions through Blender's own NLA tracks and
# compare actual evaluated vertex displacements. Do not presume the first
# animation is active, or rely on importer-specific action name suffixes.
if not fbx:
    take_samples = 0
    take_peak = 0.0
    for file in ("library-rig", "library", "library-cels", "main-only"):
        bpy.ops.wm.read_factory_settings(use_empty=True)
        scene = bpy.context.scene
        scene.render.fps = 24
        assert bpy.ops.import_scene.gltf(filepath=str(root / (file + ".glb"))) == {'FINISHED'}
        meshes = [o for o in scene.objects if o.type == "MESH" and not o.name.startswith("Icosphere")]
        arms = [o for o in scene.objects if o.type == "ARMATURE"]
        assert len(meshes) == (1 if file == "library-rig" else 2)
        assert len(arms) == {"library-rig":1, "library":2, "main-only":1, "library-cels":0}[file]
        if file != "library-rig":
            assert bpy.data.images and all(im.size[0] > 0 for im in bpy.data.images)
            assert all(o.data.uv_layers and o.data.materials for o in meshes)
        if file == "main-only":
            assert bpy.data.actions and all("Jump" not in a.name for a in bpy.data.actions)
            continue
        actors = meshes if file == "library-cels" else arms
        durations = {"Mainline Action":24}
        durations.update({"Smile":12.96} if file == "library-cels" else {"横移":12, "Jump":18})
        origins = {}
        for label, last in durations.items():
            for obj in actors:
                ad = obj.animation_data
                assert ad and set(t.name for t in ad.nla_tracks) == set(durations), (file, obj.name)
                action = ad.nla_tracks[label].strips[0].action
                assert math.dist(action.frame_range, (0, last)) < .0001, (label, action.frame_range[:])
                ad.use_nla = False
                ad.action = action
            for frame in range(math.ceil(last) + 1):
                at = min(last, frame)
                scene.frame_set(int(at), subframe=at-int(at))
                deps = bpy.context.evaluated_depsgraph_get()
                for obj in meshes:
                    result = obj.evaluated_get(deps)
                    pts = [result.matrix_world @ v.co for v in result.data.vertices]
                    if file == "library-cels":
                        visible = "Second" if label == "Smile" and frame >= 6 else "First"
                        assert ((pts[0] - pts[-1]).length > .01) == (obj.name == visible), (label, frame, obj.name)
                        continue
                    if label == "Mainline Action" and frame == 0:
                        origins[obj.name] = pts
                    t = frame / 24
                    if label == "横移":
                        x, y = -20 + 120*t, 3
                    elif label == "Jump":
                        x, y = 4 + (48*t if obj.name == "Drift" else 0), -10 - 32*t
                    else:
                        x, y = (4 + 24*t if frame < 12 else -20 + 120*(t - .5)), 3 + 12*t
                    want = ((x - 4) / 200, (3 - y) / 200)
                    for v, start in zip(pts, origins[obj.name]):
                        delta = math.dist((v.x-start.x, v.z-start.z), want)
                        assert delta < .0001, (file, label, frame, obj.name, delta)
                        take_samples += 1
                        take_peak = max(take_peak, delta)
        print("PASS Blender named clip activation", file, durations)
    print("PASS Blender independent takes", take_samples, "vertex samples; max error", take_peak*200, "px")

    # A static, shortened mainline must not clamp an unplaced native action.
    # Restore the imported Reach tracks on all objects, including the free flag.
    reach_count = 0
    reach_peak = 0.0
    for file in ("action-rig", "action-art"):
        bpy.ops.wm.read_factory_settings(use_empty=True)
        scene = bpy.context.scene
        scene.render.fps = 24
        assert bpy.ops.import_scene.gltf(filepath=str(root / (file + ".glb"))) == {'FINISHED'}
        meshes = [o for o in scene.objects if o.type == "MESH" and not o.name.startswith("Icosphere")]
        assert len(meshes) == (1 if file == "action-rig" else 3)
        for obj in scene.objects:
            ad = obj.animation_data
            if ad is None:
                continue
            assert set(t.name for t in ad.nla_tracks) == {"Mainline Action", "Reach"}
            assert math.dist(ad.nla_tracks["Mainline Action"].strips[0].action.frame_range, (0, 12)) < .0001
            ad.use_nla = False
            ad.action = ad.nla_tracks["Reach"].strips[0].action
            assert math.dist(ad.action.frame_range, (0, 48)) < .0001
        for frame in range(49):
            scene.frame_set(frame)
            deps = bpy.context.evaluated_depsgraph_get()
            for obj in meshes:
                result = obj.evaluated_get(deps)
                pts = [result.matrix_world @ v.co for v in result.data.vertices]
                if file == "action-rig":
                    pts = pts[::2]
                want = expected[frame][obj.name]
                assert len(pts) == len(want)
                delta = max(math.dist((p.x,p.z), q) for p,q in zip(pts,want))
                assert delta < .0001, (file, frame, obj.name, delta)
                reach_peak = max(reach_peak, delta)
                reach_count += len(pts)
    print("PASS Blender independent Reach IK/Smart Bone", reach_count, "vertex samples; max error", reach_peak*200, "px")

    # Import actual Blender KeyBlocks (not transformed object copies), activate
    # every named take, and evaluate the real geometry via the depsgraph.
    warp_checked = 0
    warp_peak = 0
    for file in ("warp-main","warp-actions","warp-solo"):
        bpy.ops.wm.read_factory_settings(use_empty=True)
        scene = bpy.context.scene
        scene.render.fps = 24
        assert bpy.ops.import_scene.gltf(filepath=str(root / (file + ".glb"))) == {'FINISHED'}
        mouth = scene.objects["WarpMouth"]
        keys = mouth.data.shape_keys
        names = [block.name for block in keys.key_blocks]
        assert names[1:] == [f"Warp {i+1}" for i in range(len(names)-1)]
        assert 3 <= len(names) <= 9 and len(mouth.data.vertices) == 5
        assert not any(mod.type == "ARMATURE" for mod in mouth.modifiers)
        if file != "warp-solo":
            assert any(mod.type == "ARMATURE" for mod in scene.objects["OrdinarySkin"].modifiers)
        takes = {"Animuse":24} if file == "warp-main" else {"Mainline Action":24,"Smile":12,"Lean":18}
        for label, last in takes.items():
            for owner in [keys, mouth]:
                ad = owner.animation_data
                assert ad and set(t.name for t in ad.nla_tracks) == set(takes), (file, label, owner.name)
                ad.use_nla = False
                ad.action = ad.nla_tracks[label].strips[0].action
                assert math.dist(ad.action.frame_range,(0,last)) < .0001
            for frame in range(last+1):
                scene.frame_set(frame)
                deps = bpy.context.evaluated_depsgraph_get()
                sample = mouth.evaluated_get(deps)
                pts = [sample.matrix_world @ v.co for v in sample.data.vertices]
                t = frame/24
                layer_x, radius, angle, pin_x = 15*t, 20+8*t, math.radians(10*t), 0
                if label == "Smile":
                    layer_x, radius, angle = 0, 20, math.radians(40*t)
                elif label == "Lean":
                    layer_x, radius, angle, pin_x = 0, 20, 0, -14*t/.75
                want = [(150,80),(250,80),(150,160),(250,160),
                        (180+radius*math.cos(angle)+pin_x,120+radius*math.sin(angle))]
                for p,q in zip(pts,want):
                    delta = math.dist((p.x,p.z),((q[0]+layer_x-200)/200,(120-q[1])/200))*200
                    assert delta < .001, (file, label, frame, p, q, delta)
                    warp_checked += 1
                    warp_peak = max(warp_peak,delta)
        # An editor can actually adjust the independent displacement.
        keys.animation_data_clear()
        mouth.animation_data_clear()
        for key in list(keys.key_blocks)[1:]:
            key.value = 0
        deps = bpy.context.evaluated_depsgraph_get()
        mesh = mouth.evaluated_get(deps)
        rest = mesh.data.vertices[4].co.copy()
        keys.key_blocks[1].value = 1
        bpy.context.view_layer.update()
        mesh = mouth.evaluated_get(bpy.context.evaluated_depsgraph_get())
        assert (mesh.data.vertices[4].co-rest).length > .01 and len(mesh.data.vertices) == 5
    print("PASS Blender GLB shape keys", warp_checked, "sampled vertices; max error", warp_peak, "px; directly editable")

    # Resolve named actions both on the mesh's independent shape keys and
    # on its layer transform, then inspect Blender's own evaluated geometry.
    sys.path.insert(0, str(Path(__file__).resolve().parent))
    sys.dont_write_bytecode = True
    from contour import CASES, compare, pin_position
    checked = frames = 0
    peak = 0
    for file, clips in CASES.items():
        bpy.ops.wm.read_factory_settings(use_empty=True)
        scene = bpy.context.scene
        scene.render.fps = 24
        assert bpy.ops.import_scene.gltf(filepath=str(root/(file+".glb"))) == {'FINISHED'}
        lip = scene.objects["Lip"]
        keys = lip.data.shape_keys
        assert keys and 2 <= len(keys.key_blocks) <= 9 and not lip.data.uv_layers
        assert lip.data.materials and not lip.modifiers
        for label, duration in clips.items():
            for owner in (lip, keys):
                ad = owner.animation_data
                assert ad and set(t.name for t in ad.nla_tracks) == set(clips), (file,label,owner.name)
                ad.use_nla = False
                ad.action = ad.nla_tracks[label].strips[0].action
                assert math.dist(ad.action.frame_range,(0,24*duration)) < .001
            for frame in range(round(24*duration)+1):
                scene.frame_set(frame)
                sample = lip.evaluated_get(bpy.context.evaluated_depsgraph_get())
                points = [sample.matrix_world @ v.co for v in sample.data.vertices]
                xy = [(200+200*v.x,120-200*v.z) for v in points]
                error, _ = compare(file,label,frame/24,xy)
                peak = max(peak,error)
                checked += len(points)
                frames += 1
        keys.animation_data_clear()
        lip.animation_data_clear()
        for key in list(keys.key_blocks)[1:]:
            key.value = 0
        bpy.context.view_layer.update()
        mesh = lip.evaluated_get(bpy.context.evaluated_depsgraph_get())
        before = [v.co.copy() for v in mesh.data.vertices]
        keys.key_blocks[1].value = 1
        bpy.context.view_layer.update()
        mesh = lip.evaluated_get(bpy.context.evaluated_depsgraph_get())
        assert max((v.co-a).length for v,a in zip(mesh.data.vertices,before)) > .002
    print(f"PASS Blender GLB vector shape keys: {checked} vertices / {frames} frames, peak {peak:.8f}px; editable")

    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.render.fps = 24
    assert bpy.ops.import_scene.gltf(filepath=str(root/"vector-cage.glb")) == {'FINISHED'}
    card = scene.objects["Caged"]
    assert card.data.uv_layers and card.data.shape_keys and card.data.materials
    pin_peak = 0
    for label, duration in CASES["mouth-cage"].items():
        for owner in (card,card.data.shape_keys):
            ad = owner.animation_data
            ad.use_nla = False
            ad.action = ad.nla_tracks[label].strips[0].action
        for frame in range(round(duration*24)+1):
            scene.frame_set(frame)
            mesh = card.evaluated_get(bpy.context.evaluated_depsgraph_get())
            v = mesh.matrix_world @ mesh.data.vertices[4].co
            err = math.dist((v.x*200+200,120-v.z*200),pin_position(label,frame/24))
            assert err < .001, (frame,label,v,err)
            pin_peak = max(pin_peak,err)
    print(f"PASS Blender GLB caged vector: 57 Smart Bone poses; peak {pin_peak:.8f}px")

    from contour import STACK_FILE, STACK_CLIPS, layered_reference, compare_layered
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.render.fps = 24
    assert bpy.ops.import_scene.gltf(filepath=str(root/(STACK_FILE+".glb"))) == {'FINISHED'}
    obj = scene.objects["Window"]
    assert obj.data.shape_keys and len(obj.data.materials) == 3 and not obj.data.uv_layers
    owners = (obj, obj.data.shape_keys)
    count = vertices = 0
    peak = 0
    for label, duration in STACK_CLIPS.items():
        for owner in owners:
            ad = owner.animation_data
            ad.use_nla = False
            ad.action = ad.nla_tracks[label].strips[0].action
        for frame in range(round(duration*24)+1):
            scene.frame_set(frame)
            mesh = obj.evaluated_get(bpy.context.evaluated_depsgraph_get())
            xyz = [mesh.matrix_world @ v.co for v in mesh.data.vertices]
            assert len(mesh.data.polygons) == 14 and len(xyz) == 18
            parts = [{i for p in mesh.data.polygons if p.material_index == m for i in p.vertices}
                     for m in range(3)]
            parts.sort(key=lambda part: -xyz[min(part)].y)
            assert len(set().union(*parts)) == len(xyz) and list(map(len,parts)) == [8,5,5]
            for part, (ids,want) in enumerate(zip(parts,layered_reference(label,frame/24))):
                xy = [(200+200*xyz[i].x,120-200*xyz[i].z) for i in ids]
                assert all(abs(xyz[i].y + .0001*part/3) < 1e-7 for i in ids)
                peak = max(peak, compare_layered(part,xy,want))
                vertices += len(ids)
            count += 1
    for owner in owners: owner.animation_data_clear()
    keys = list(obj.data.shape_keys.key_blocks)[1:]
    for key in keys:
        key.value = 0
    bpy.context.view_layer.update()
    mesh = obj.evaluated_get(bpy.context.evaluated_depsgraph_get())
    initial = [v.co.copy() for v in mesh.data.vertices]
    peaks = []
    for key in keys:
        key.value = 1
        bpy.context.view_layer.update()
        mesh = obj.evaluated_get(bpy.context.evaluated_depsgraph_get())
        peaks.append(max((v.co-a).length for v,a in zip(mesh.data.vertices,initial)))
        key.value = 0
    assert max(peaks) > .005
    print(f"PASS Blender GLB stacked concave: {count} frames / {vertices} vertices, peak {peak:.8f}px; shared editable keys")
