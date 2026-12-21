"""Independent GLB reader: compare actual animated, skinned vertices to Swift Pose."""
import json, math, struct, sys
from pathlib import Path

folder = Path(sys.argv[1])
expected = json.loads((folder / "expected.json").read_text(encoding="utf-8"))
count = 0
worst = 0.0


def matmul(a, b):
    return [[sum(x*y for x, y in zip(row, col)) for col in zip(*b)] for row in a]


def apply(a, v):
    return tuple(sum(x*y for x, y in zip(row, (*v, 1))) for row in a[:3])


def trs(node):
    x, y, z = node["translation"]
    qx, qy, qz, qw = node["rotation"]
    assert qx == qy == 0 and abs(qw*qw + qz*qz - 1) < 0.000001
    sx, sy, sz = node["scale"]
    a, b = 1 - 2*qz*qz, 2*qz*qw
    return [[a*sx, -b*sy, 0, x], [b*sx, a*sy, 0, y], [0, 0, sz, z], [0, 0, 0, 1]]


def read(name):
    blob = (folder / (name + ".glb")).read_bytes()
    assert struct.unpack_from("<4sII", blob) == (b"glTF", 2, len(blob))
    size, tag = struct.unpack_from("<I4s", blob, 12)
    assert tag == b"JSON" and size % 4 == 0
    doc = json.loads(blob[20:20+size])
    buf = blob[28+size:]
    assert struct.unpack_from("<I4s", blob, 20+size) == (len(buf), b"BIN\0")
    assert 0 <= len(buf) - doc["buffers"][0]["byteLength"] <= 3
    assert "NEVER_VISIBLE" not in str(doc) and "Private title" not in str(doc)
    assert "uri" not in doc["buffers"][0] and all("uri" not in i for i in doc.get("images", []))

    def view(i):
        obj = doc["bufferViews"][i]
        start, length = obj["byteOffset"], obj["byteLength"]
        assert start % 4 == 0 and start + length <= doc["buffers"][0]["byteLength"]
        return buf[start:start+length]

    def decode(a):
        n = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16}[a["type"]]
        fmt = "<" + str(n) + {5126: "f", 5123: "H"}[a["componentType"]]
        values = list(struct.iter_unpack(fmt, view(a["bufferView"])))
        assert len(values) == a["count"] and all(math.isfinite(x) for vec in values for x in vec)
        return values

    access = [decode(a) for a in doc["accessors"]]
    for image in doc.get("images", []):
        assert view(image["bufferView"])[:8] == b"\x89PNG\r\n\x1a\n"
    return doc, access


for file in ("rig", "art", "switch", "static", "robot-rig", "action-rig", "action-art"):
    doc, acc = read(file)
    name = file.removeprefix("action-")
    nodes = doc["nodes"]
    if name == "static":
        assert "animations" not in doc and "skins" not in doc
        continue
    if file.startswith("action-"):
        assert [a["name"] for a in doc["animations"]] == ["Mainline Action", "Reach"]
        main, anim = doc["animations"]
        assert all(len(acc[s["input"]]) == 13 for s in main["samplers"])
        assert all(len(set(acc[s["output"]])) == 1 for s in main["samplers"])
        assert all(len(acc[s["input"]]) == 49 for s in anim["samplers"])
    else:
        anim = doc["animations"][0]
    inputs = {s["input"] for s in anim["samplers"]}
    assert len(inputs) == 1
    times = [x[0] for x in acc[inputs.pop()]]
    assert times[0] == 0 and all(a < b for a, b in zip(times, times[1:]))
    if name == "robot-rig":
        assert len(times) == 601 and times[-1] == 20
        continue
    parents = {child: i for i, n in enumerate(nodes) for child in n.get("children", [])}
    assert len(parents) + len(doc["scenes"][0]["nodes"]) == len(nodes)
    for frame, at in enumerate(times):
        assert abs(at - frame / 24) < 1e-6
        for ch in anim["channels"]:
            target = ch["target"]
            sampler = anim["samplers"][ch["sampler"]]
            assert sampler["interpolation"] == "STEP"
            nodes[target["node"]][target["path"]] = acc[sampler["output"]][frame]
        world = {}
        for i, n in enumerate(nodes):
            if "skin" in n:
                continue
            m = trs(n)
            world[i] = matmul(world[parents[i]], m) if i in parents else m
        for i, n in enumerate(nodes):
            if "mesh" not in n:
                continue
            prim = doc["meshes"][n["mesh"]]["primitives"][0]
            attr = {key: acc[aid] for key, aid in prim["attributes"].items()}
            pos = attr["POSITION"]
            assert max(v[0] for v in acc[prim["indices"]]) < len(pos)
            if "skin" in n:
                skin = doc["skins"][n["skin"]]
                mats = []
                for joint, ibm in zip(skin["joints"], acc[skin["inverseBindMatrices"]]):
                    inverse = [ibm[j::4] for j in range(4)]
                    mats.append(matmul(world[joint], inverse))
                actual = []
                for xyz, ids, ws in zip(pos, attr["JOINTS_0"], attr["WEIGHTS_0"]):
                    assert abs(sum(ws) - 1) < 1e-6 and min(ws) >= 0
                    points = [(apply(mats[j], xyz), w) for j, w in zip(ids, ws) if w]
                    actual.append(tuple(sum(q[k]*w for q, w in points) for k in range(2)))
            else:
                actual = [apply(world[i], v) for v in pos]
            if name == "switch":
                dist = math.dist(actual[0], actual[-1])
                active = ("A" if frame < 12 else "B") == n["name"]
                assert (dist > .01) == active
                continue
            if name == "rig":
                actual = actual[::2]  # guide head and tip
            target = expected[frame][n["name"]]
            assert len(actual) == len(target)
            for got, want in zip(actual, target):
                delta = math.dist(got[:2], want)
                worst = max(worst, delta)
                assert delta < 3e-6, (name, frame, n["name"], delta, got, want)
                count += 1
print(f"PASS GLB readback: {count} world-space positions, worst error {worst*200:.7f}px, rig cut checked at 12/24s")


# Independent take decoder. Verify three local clocks and every reconstructed
# weighted vertex against closed-form motion, not Swift-exported expectations.
def sample_takes(name, names):
    doc, acc = read(name)
    assert [a["name"] for a in doc["animations"]] == list(names)
    nodes = doc["nodes"]
    parents = {child: i for i, n in enumerate(nodes) for child in n.get("children", [])}
    bindings = None
    for take in doc["animations"]:
        label = take["name"]
        inputs = {s["input"] for s in take["samplers"]}
        assert len(inputs) == 1
        clock = inputs.pop()
        times = [x[0] for x in acc[clock]]
        length = names[label]
        assert len(times) == math.ceil(length * 24) + 1
        assert abs(times[-1] - length) < 1e-6 and times[0] == 0
        assert doc["accessors"][clock]["min"] == [0]
        assert abs(doc["accessors"][clock]["max"][0] - length) < 1e-6
        assert all(a < b for a, b in zip(times, times[1:]))
        channels = {}
        for channel in take["channels"]:
            target = channel["target"]
            binding = (target["node"], target["path"])
            assert binding not in channels
            sampler = take["samplers"][channel["sampler"]]
            values = acc[sampler["output"]]
            if target["path"] == "weights":
                mesh = doc["meshes"][nodes[target["node"]]["mesh"]]
                n = len(mesh["primitives"][0]["targets"])
                assert doc["accessors"][sampler["output"]]["type"] == "SCALAR"
                assert len(values) == n*len(times) and all(0 <= w <= 1 for w, in values)
                values = [tuple(x[0] for x in values[i:i+n]) for i in range(0,len(values),n)]
            assert len(values) == len(times) and sampler["interpolation"] == "STEP"
            channels[binding] = values
        assert channels and (bindings is None or channels.keys() == bindings)
        bindings = set(channels)
        for frame, t in enumerate(times):
            assert abs(t - min(frame / 24, length)) < 1e-6
            for (i, path), values in channels.items():
                nodes[i][path] = values[frame]
            world = {}
            for i, node in enumerate(nodes):
                if "skin" in node:
                    continue
                m = trs(node)
                world[i] = matmul(world[parents[i]], m) if i in parents else m
            yield label, frame, t, nodes, world, doc, acc


sample_count = 0
library_peak = 0
for source in ("library", "library-rig", "main-only"):
    takes = {"Animuse": 1} if source == "main-only" else {"Mainline Action": 1, "横移": .5, "Jump": .75}
    for label, frame, t, nodes, world, doc, acc in sample_takes(source, takes):
        assert len(doc["skins"]) == (2 if source == "library" else 1)
        assert len(doc.get("images", [])) == (0 if source == "library-rig" else 2)
        if label == "横移":
            x, y = -20 + 120*t, 3
        elif label == "Jump":
            x, y = 4, -10 - 32*t
        else:
            x, y = (4 + 24*t if frame < 12 else -20 + 120*(t - .5)), 3 + 12*t
        for node in nodes:
            if "mesh" not in node:
                continue
            layer_move = 48*t if label == "Jump" and node["name"] == "Drift" else 0
            skin = doc["skins"][node["skin"]]
            assert len(skin["joints"]) == 1
            ibm, = acc[skin["inverseBindMatrices"]]
            deform = matmul(world[skin["joints"][0]], [ibm[j::4] for j in range(4)])
            primitive, = doc["meshes"][node["mesh"]]["primitives"]
            if source != "library-rig":
                pbr = doc["materials"][primitive["material"]]["pbrMetallicRoughness"]
                assert pbr["baseColorFactor"][3] == (.5 if node["name"] == "Drift" else 1)
            attr = {key: acc[aid] for key, aid in primitive["attributes"].items()}
            for v, ids, weights in zip(attr["POSITION"], attr["JOINTS_0"], attr["WEIGHTS_0"]):
                assert ids[0] == 0 and weights == (1, 0, 0, 0)
                want = (v[0] - 1 + (x + layer_move) / 200, v[1] + .6 - y / 200)
                got = apply(deform, v)[:2]
                error = math.dist(got, want) * 200
                assert error < .0001, (source, label, frame, node["name"], got, want)
                library_peak = max(error, library_peak)
                sample_count += 1

for label, frame, t, nodes, world, doc, acc in sample_takes("library-cels", {"Mainline Action":1, "Smile":.54}):
    assert len(doc["images"]) == 2
    visible = [n["name"] for n in nodes if "mesh" in n and n["scale"][0] > 0]
    assert visible == (["Second"] if label == "Smile" and frame >= 6 else ["First"]), (label, frame, visible)

print(f"PASS GLB independent takes: {sample_count} vertex samples, max error {library_peak:.7f}px; "
      "mainline + 2 sources, layer-only held switch and fractional endpoint")

def expected_warp(label, t):
    # An analytically specified five-vertex triangle fan. At the center the
    # Native Smart Bone drives the joint rotation about (180,120). Neither
    # this arithmetic nor the GLB accessor parser uses Animuse's warp solver.
    layer_x, radius, angle, pin_x = 15*t, 20+8*t, math.radians(10*t), 0
    if label == "Smile":
        layer_x, radius, angle = 0, 20, math.radians(40*t)
    elif label == "Lean":
        layer_x, radius, angle, pin_x = 0, 20, 0, -14*t/.75
    authored = [(150,80),(250,80),(150,160),(250,160),
                (180+radius*math.cos(angle)+pin_x,120+radius*math.sin(angle))]
    return [((x+layer_x-200)/200,(120-y)/200) for x,y in authored]

morph_total, morph_peak = 0, 0.0
for name in ("warp-main","warp-actions","warp-solo","warp-legacy"):
    doc, acc = read(name)
    n = next(i for i,node in enumerate(doc["nodes"]) if node["name"] == "WarpMouth")
    node = doc["nodes"][n]
    mesh = doc["meshes"][node["mesh"]]
    prim, = mesh["primitives"]
    if name == "warp-legacy":
        assert "targets" not in prim and "weights" not in mesh and len(doc["skins"]) == 1
        continue
    targets = prim["targets"]
    assert "skin" not in node and "JOINTS_0" not in prim["attributes"] and all(set(t)=={"POSITION"} for t in targets)
    assert len(targets) == len(mesh["extras"]["targetNames"]) and 2 <= len(targets) <= 8
    assert mesh["weights"] == [0]*len(targets)
    assert not (name == "warp-solo" and "skins" in doc)
    if name != "warp-solo":
        assert len(doc["skins"]) == 1 and any("skin" in row for row in doc["nodes"])
    expected_names = [("Animuse",1)] if name == "warp-main" else [("Mainline Action",1),("Smile",.5),("Lean",.75)]
    assert [a["name"] for a in doc["animations"]] == [k for k,_ in expected_names]
    assert [x[0] for x in acc[prim["indices"]]] == [0,2,4,2,3,4,3,1,4,1,0,4]
    assert acc[prim["attributes"]["TEXCOORD_0"]] == [(0,0),(1,0),(0,1),(1,1),(.5,.5)]
    vertices = acc[prim["attributes"]["POSITION"]]
    displacement = [acc[t["POSITION"]] for t in targets]
    assert all(len(d) == len(vertices) == 5 for d in displacement)
    assert all(abs(d[j][0]) + abs(d[j][1]) < 1e-9 for d in displacement for j in range(4))
    for take, (label, end) in zip(doc["animations"], expected_names):
        samplers = {c["target"]["path"]:take["samplers"][c["sampler"]]
                    for c in take["channels"] if c["target"]["node"] == n}
        sampler = samplers["weights"]
        assert sampler["interpolation"] == "STEP"
        times = [v[0] for v in acc[sampler["input"]]]
        assert len(times) == math.ceil(end*24)+1 and times[0] == 0 and abs(times[-1]-end) < 1e-7
        flat = [v[0] for v in acc[sampler["output"]]]
        assert doc["accessors"][sampler["output"]]["type"] == "SCALAR"
        assert len(flat) == len(times)*len(targets) and min(flat) >= 0 and max(flat) <= 1
        assert any(w > 0.001 for w in flat)
        for i,t in enumerate(times):
            props = dict(node)
            for path in ("translation","rotation","scale"):
                if path in samplers:
                    props[path] = acc[samplers[path]["output"]][i]
            for j, want in enumerate(expected_warp(label,t)):
                w = flat[i*len(targets):(i+1)*len(targets)]
                local = [v+sum(w[k]*displacement[k][j][p] for k in range(len(targets))) for p,v in enumerate(vertices[j])]
                got = apply(trs(props), local)[:2]
                error = math.dist(got,want)*200
                assert error < .001, (name,label,i,j,got,want,error)
                morph_total += 1
                morph_peak = max(morph_peak,error)
print(f"PASS GLB morph independent POSITION + weights: {morph_total} vertices, max {morph_peak:.8f}px; fixed UVs/topology and unchanged ordinary skin")


from contour import CASES, compare, pixels, reference, pin_position

contour_total = contour_frames = area_total = 0
error_max = chord_max = diff_max = 0
for file, clips in {**CASES, "vector-cage":CASES["mouth-cage"]}.items():
    for label, frame, time, nodes, world, data, acc in sample_takes(file, clips):
        assert len(data.get("images", [])) == (1 if file in ("mouth-cage","vector-cage") else 0)
        assert "skins" not in data
        for index, node in enumerate(nodes):
            primitive, = data["meshes"][node["mesh"]]["primitives"]
            attr = primitive["attributes"]
            weights = node["weights"]
            deltas = [acc[k["POSITION"]] for k in primitive["targets"]]
            assert len(deltas) == len(weights) and 1 <= len(weights) <= 8
            vertices = []
            for j, rest in enumerate(acc[attr["POSITION"]]):
                xyz = [v + sum(w*d[j][k] for w,d in zip(weights,deltas)) for k,v in enumerate(rest)]
                x,y,z = apply(world[index], xyz)
                vertices.append((x*200+200,120-y*200))
            if node["name"] == "Caged":
                assert "TEXCOORD_0" in attr and len(vertices) == 5
                assert math.dist(vertices[-1], pin_position(label,time)) < .001
                expected = [(150,80),(250,80),(150,160),(250,160)]
                assert max(math.dist(a,b) for a,b in zip(vertices,expected)) < .001
                continue
            assert node["name"] == "Lip" and set(attr) == {"POSITION"}
            material = data["materials"][primitive["material"]]
            assert "KHR_materials_unlit" in material["extensions"] and material["alphaMode"] == "BLEND"
            paint = material["pbrMetallicRoughness"]
            assert "baseColorTexture" not in paint
            expected_color = [((c/255+.055)/1.055)**2.4 for c in (192,68,136)] + [.6]
            assert math.dist(paint["baseColorFactor"], expected_color) < 1e-7
            peak, mid = compare(file,label,time,vertices)
            contour_total += len(vertices)
            contour_frames += 1
            error_max = max(error_max,peak)
            chord_max = max(chord_max,mid)
            # Rasterize the decoded triangles. Compare their union to a
            # separate high-resolution path, including both sides of a dial.
            ids = [v for v, in acc[primitive["indices"]]]
            assert len(ids) == (len(vertices)-1)*3
            tris = [[vertices[i] for i in ids[n:n+3]] for n in range(0,len(ids),3)]
            assert all((b[0]-a[0])*(c[1]-a[1]) < (c[0]-a[0])*(b[1]-a[1]) for a,b,c in tris)
            curve = reference(file,label,time)
            oracle = pixels([[curve(top,i/256) for top in (True,False) for i in range(256)]])
            visible = pixels(tris)
            diff = len(visible ^ oracle) / len(oracle)
            assert diff < .012, (file, label, time, len(visible), len(oracle), diff)
            area_total += len(oracle)
            diff_max = max(diff_max,diff)
print(f"PASS GLB solid contours: {contour_total} vertices / {contour_frames} frames, {error_max:.8f}px peak; "
      f"{chord_max:.6f}px max curve midpoint; {area_total} inside pixels, {diff_max:.3%} peak raster disagreement")

from contour import STACK_FILE, STACK_CLIPS, PAINT, layered_reference, painted_reference, compare_layered, near_boundary

stack_count = vertices_count = colors_count = edge_ties = 0
stack_peak = 0
for label, frame, time, nodes, world, data, acc in sample_takes(STACK_FILE,STACK_CLIPS):
    assert len(nodes) == 1 and len(data["meshes"]) == 1 and not data.get("skins") and not data.get("images")
    row, = nodes
    mesh, = data["meshes"]
    parts = mesh["primitives"]
    assert row["name"] == mesh["name"] == "Window" and len(parts) == 3 and len(row["weights"]) == len(mesh["weights"])
    assert len(set(p["material"] for p in parts)) == 3
    painted = {}
    weights = row["weights"]
    depth = -1
    for part, (primitive, wanted, color) in enumerate(zip(parts,layered_reference(label,time),PAINT)):
        material = data["materials"][primitive["material"]]
        pbr = material["pbrMetallicRoughness"]
        assert material["alphaMode"] == "OPAQUE" and "KHR_materials_unlit" in material["extensions"]
        assert math.dist(pbr["baseColorFactor"], [((c/255+.055)/1.055)**2.4 for c in color] + [1]) < 1e-9
        assert set(primitive["attributes"]) == {"POSITION"}
        deltas = [acc[x["POSITION"]] for x in primitive["targets"]]
        assert len(deltas) == len(weights)
        assert all(abs(x[2]) < 1e-9 for delta in deltas for x in delta)
        if part == 2:
            assert max(abs(x) for delta in deltas for v in delta for x in v) < 1e-8
        vertices = []
        for j,v in enumerate(acc[primitive["attributes"]["POSITION"]]):
            pos = [v[k] + sum(w*d[j][k] for w,d in zip(weights,deltas)) for k in range(3)]
            x,y,z = apply(world[0],pos)
            assert z > depth and abs(z-1e-4*part/3) < 1e-9
            vertices.append((x*200+200,120-y*200))
        depth = z
        peak = compare_layered(part,vertices,wanted)
        stack_peak = max(peak,stack_peak)
        vertices_count += len(vertices)
        indices = [k for k, in acc[primitive["indices"]]]
        assert len(indices) == 3*(len(vertices)-(2 if part == 0 else 1))
        triangles = [[vertices[i] for i in indices[k:k+3]] for k in range(0,len(indices),3)]
        assert all((b[0]-a[0])*(c[1]-a[1]) < (c[0]-a[0])*(b[1]-a[1]) for a,b,c in triangles)
        painted.update({xy:color for xy in pixels(triangles)})
    oracle = painted_reference(label,time)
    disagreements = [xy for xy in painted.keys() | oracle.keys() if painted.get(xy) != oracle.get(xy)]
    # A GLSL edge tie at exactly a pixel center may flip at sub-ULP
    # roundoff. Only excuse disagreements within the numerical budget.
    rings = layered_reference(label,time)
    assert all(near_boundary(xy,rings) for xy in disagreements), (label,frame,disagreements[:10])
    edge_ties += len(disagreements)
    colors_count += len(oracle)
    stack_count += 1
print(f"PASS GLB stacked concave: {stack_count} frames / {vertices_count} vertices, {stack_peak:.8f}px peak; "
      f"{colors_count} painter-order pixels, {edge_ties} on-edge ties and no off-edge discrepancies")
