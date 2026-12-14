"""Run only in Blender in a new background factory-startup scene."""
from pathlib import Path
import bpy
import sys

root=Path(sys.argv[-1])
for name in ("islands","combined"):
    path=root/(name+".obj")
    expected=[]
    tex=[]
    for line in path.read_text().splitlines():
        tokens=line.split()
        if tokens[0]=="vt":
            tex.append(tuple(map(float,tokens[1:])))
        if tokens[0]=="f":
            expected.extend(tex[int(pair.split('/')[1])-1] for pair in tokens[1:])
    prior=set(bpy.data.objects)
    assert bpy.ops.wm.obj_import(filepath=str(path),use_split_objects=True)=={'FINISHED'}
    new=sorted(set(bpy.data.objects)-prior,key=lambda obj:obj.name)
    assert len(new)==(1 if name=='islands' else 2)
    actual=[]
    for obj in new:
        assert obj.type=="MESH"
        assert len(obj.data.uv_layers)==1
        for uv in obj.data.uv_layers.active.data: actual.append(tuple(uv.uv))
    assert len(actual)==len(expected)
    worst=max(abs(x-y) for a,b in zip(expected,actual) for x,y in zip(a,b))
    assert worst < 1e-6,(worst,actual[:6],expected[:6])
    print(f"PASS Blender {bpy.app.version_string} {name}: {len(new)} objects, {len(actual)} OBJ/UV loops, worst Δ={worst:.9g}.")
