"""Oracle for the source-preserving path. The original third-party files
and derivatives stay in private temporary test space, never the proof pack."""
from pathlib import Path
from zipfile import ZipFile
from math import isclose
from hashlib import sha256
import os, json, re
from rail_proof import layers

MEMBER = "Project.mohoproj"
BASE = ("ball.moho","rocket.moho","skeleton.moho","hand puppet.moho","virus.moho",
        "Check-Line.mohoproj","SlickObjectTransition.mohoproj")
MORE = ("ayman.moho","ep01_scene1_redwater.moho","ep02_sc01_open_loop_hook.moho")


def raw(path, output=False):
    if path.suffix == ".mohoproj":
        return path.read_bytes()
    with ZipFile(path) as z:
        if output:
            assert z.testzip() is None and z.namelist() == [MEMBER]
        return z.read(MEMBER)


def verify(work):
    data = []
    for key, names in (("MOHO_FIXTURES",BASE),("MOHO_SWITCH_FIXTURES",MORE)):
        if not os.getenv(key): continue
        root = Path(os.environ[key])
        for name in names:
            path = root / name
            src = raw(path)
            info = json.loads((work / ("SourcePatch-"+name+".json")).read_text())
            assert sha256(path.read_bytes()).hexdigest() == info["sha256"]
            copy = raw(work / ("SourcePatch-"+name+".moho"),True)
            a,b = json.loads(src), json.loads(copy)
            u = next(l for l in layers(a) if l["uuid"].lower()==info["id"])
            v = next(l for l in layers(b) if l["uuid"].lower()==info["id"])
            assert v["visible"] is not u["visible"]
            v["visible"] = u["visible"]
            x,y = u["transforms"]["translation"],v["transforms"]["translation"]
            start,end = (a["project_data"][z] for z in ("start_frame","end_frame"))
            unit = a["project_data"]["height"]/2
            assert len(y["when"]) == len(y["val"]) == len(y["interp"])
            assert [t for t in y["when"] if start<=t<=end] == list(range(start,end+1))
            for t,value,interp in zip(y["when"],y["val"],y["interp"]):
                if t < start or t > end:
                    i = x["when"].index(t)
                    assert x["val"][i] == value and x["interp"][i] == interp
                    continue
                assert isclose(value["x"]*unit,12+36*(t-start)/(end-start),abs_tol=1e-6)
                assert isclose(-value["y"]*unit,-7,abs_tol=1e-6)
                assert value["z"] == x["val"][0]["z"]
            for key in ("when","val","interp"): y[key]=x[key]
            assert a == b, (name, "unexpected non-target change")
            assert int(info["retained"]) >= len(src)*.85
            data.append(dict(name=name,sha256=info["sha256"],version=a["version"],
                             sourceBytes=len(src),unchangedBytes=int(info["retained"]),
                             frames=end-start+1,nonTargetFieldsEqual=True))
    if data:
        print("PASS native source overlay, Python independent full-tree comparison:",
              len(data),"public docs;",sum(o["frames"] for o in data),"XY frame pairs;",
              sum(o["unchangedBytes"] for o in data),"original bytes retained, no non-target field differences")
        if os.getenv("MOHO_QA"):
            dest=Path(os.environ["MOHO_QA"])
            dest.mkdir(exist_ok=True,parents=True)
            (dest/"Public-Overlay.json").write_text(json.dumps(data,ensure_ascii=False,indent=2)+"\n")
    original = json.loads(raw(work/"Koi.moho"))
    patched = json.loads(raw(work/"Reef.moho",True))
    assert original["doc_uuid"] == patched["doc_uuid"]
    assert original["version"] == patched["version"]
    assert original["project_data"] == patched["project_data"]
    assert original["layers"][0]["actions"] == patched["layers"][0]["actions"]
    for a,b in zip(layers(original), layers(patched)):
        assert a["uuid"] == b["uuid"]
        if "actions" in a: assert a["actions"] == b["actions"]
        if "transforms" in a:
            for key in ("translation","rotation_z","scale"):
                x,y = a["transforms"][key],b["transforms"][key]
                assert x.get("actions") == y.get("actions")
                assert x["val"][0] == y["val"][0]
        if a["type"]=="SwitchLayer":
            assert a["switch_keys"].get("actions") == b["switch_keys"].get("actions")
            assert b["switch_keys"]["when"] == [0,1,14,20,45]
    original_body = next(row for row in layers(original) if row["name"] == "鱼身")
    patched_body = next(row for row in layers(patched) if row["name"] == "鱼身 / 重着色")
    for idx, width, rgba in [(2, 6, (34,54,178,224)), (3, 3, (255,146,34,255))]:
        before = original_body["mesh"]["shapes"][idx]
        after = patched_body["mesh"]["shapes"][idx]
        assert before["has_outline"] is False and after["has_outline"] is True
        assert isclose(after["style"]["line_width"] * original["project_data"]["height"], width)
        assert after["style"]["line_color"]["when"] == before["style"]["line_color"]["when"] == [0]
        assert after["style"]["line_color"]["interp"] == before["style"]["line_color"]["interp"]
        assert tuple(round(after["style"]["line_color"]["val"][0][c]*255) for c in "rgba") == rgba
        # Point/segment metadata, inherited styles and all other object data stay identical.
        from copy import deepcopy
        a, b = deepcopy(before), deepcopy(after)
        for obj in (a,b):
            del obj["has_outline"], obj["style"]["line_width"], obj["style"]["line_color"]["val"]
            if idx == 2:
                del obj["style"]["fill_color"]
        assert a == b
    print("PASS source overlay: two independent outline flavors, preserved all non-target shape fields and key metadata")
    assert patched["animated_values"]["timeline_markers"]["when"] == [-1000000,1,26,51]
    bones = patched["layers"][0]["skeleton"]["bones"]
    for i, bone in enumerate(original["layers"][0]["skeleton"]["bones"]):
        for key in ("anim_pos","anim_angle","anim_scale"):
            x,y = bone[key],bones[i][key]
            assert x["val"][0] == y["val"][0]
            assert x.get("actions")==y.get("actions")
    assert json.loads((work/"Reef.receipt.json").read_text())["verifiedInDesktopMoho"] is False
    print("PASS raw overlay: original UUIDs, setup and action branches, switch and marker timing, developer-only acceptance flag")


def pixels(work,render,Image):
    def get(name,n):
        path = work/(name+".html")
        _,svg,_ = render.extract(path)
        return dict(render.frames(path,svg,480,270,1,range(n)))
    for before,name,n in [("Koi","Reef",51),("Helio","Orbit",48)]:
        target,returned,old = get(name+"-Target",n),get(name,n),get(before,n)
        assert len(target) == len(returned) == len(old) == n
        assert len(set(returned.values())) == n
        diffs = [sum(a!=b for a,b in zip(target[f],returned[f])) for f in range(n)]
        assert max(diffs) <= 128,(name,diffs)
        changed = sum(returned[i]!=old[i] for i in range(n))
        assert changed >= n-1,(name,changed)
        sheet = Image.new("RGB",(960,810))
        for row,i in enumerate((0,n//2,n-1)):
            for col,d in enumerate((old,returned)):
                im = Image.frombytes("RGBA",(480,270),d[i],"raw","BGRA")
                sheet.paste(im.convert("RGB"),(480*col,270*row))
        sheet.save(work/(name+".png"))
        print("PASS",name,"edited vs patched HTML:",diffs.count(0),"/",n,"exact;",
              "worst differing bytes",max(diffs),";",changed,"frames differ from the unmodified original")

