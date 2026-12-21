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


def source_counts(work):
    source = raw(work / "Sources.moho")
    clean = raw(work / "Rebuilt.moho", True)
    assert raw(work / "Sources-Copy.moho", True) == source
    receipt = json.loads((work / "Sources-Receipt.json").read_bytes())
    assert b"PRIVATE_" in source and b"PRIVATE_" not in clean
    assert "PRIVATE_" not in str(receipt) and not receipt["verifiedInDesktopMoho"]
    for key, data in (("recorded", source), ("output", clean)):
        doc = json.loads(data)
        kinds = [layer["type"] for layer in layers(doc)]
        counts = receipt["sourceReview"][key]
        assert counts["styles"] == len(doc["styles"])
        assert counts["particles"] == kinds.count("ParticleLayer")
        assert counts["meshes"] == kinds.count("MeshLayer")
        assert counts["other"] == kinds.count("PRIVATE_UNSUPPORTED")
        assert counts["skippedMeshes"] == (1 if key == "recorded" else 0)
        assert not counts["incomplete"]
    loss = {f["code"]: f["count"] for f in receipt["findings"]
            if f["code"].startswith("source.") and f["level"] == "omitted"}
    assert loss == {"source.styles": 2, "source.particles": 1,
                    "source.nestedMeshes": 1, "source.unsupported": 1}
    print("PASS raw source/clean ZIP vs. local loss receipt; overlay JSON unchanged")


def verify(work):
    if os.getenv("MOHO_FIXTURES"):
        from sparse_position_proof import verify as sparse_positions
        sparse_positions(Path(os.environ["MOHO_FIXTURES"]), work)
    source_counts(work)
    order_end(work)
    fractional_clocks(work)
    deformation(work)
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
    order_pixels(work,render)
    deformation_pixels(work,render)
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


def reordered(text, path, order):
    """Independent byte oracle: move original raw JSON tokens and nothing
    else, retaining every delimiter (including unusual spacing) in its slot."""
    decoder = json.JSONDecoder()
    def ws(i):
        while text[i].isspace():
            i += 1
        return i
    def entries(i):
        obj = text[i] == "{"
        assert obj or text[i] == "["
        i, n = ws(i + 1), 0
        while text[i] not in "}]":
            key = n
            if obj:
                key, i = decoder.raw_decode(text, i)
                i = ws(i)
                assert text[i] == ":"
                i = ws(i + 1)
            _, end = decoder.raw_decode(text, i)
            yield key, (i, end)
            i = ws(end)
            if text[i] == ",":
                i = ws(i + 1)
            n += 1
    at = ws(0)
    for key in path:
        at = dict(entries(at))[key][0]
    assert text[at] == "["
    spans = dict(entries(at))
    assert sorted(order) == list(spans)
    values = [text[a:b] for a,b in spans.values()]
    for i in reversed(range(len(order))):
        start, end = spans[i]
        text = text[:start] + values[order[i]] + text[end:]
    return text


def order_end(work):
    paper = raw(work/"PaperFlight.moho").decode()
    expected = reordered(paper, ("layers",2,"layers"), [1,0])
    expected = reordered(expected, ("layers",), [1,0,2,3])
    assert raw(work/"SlotSwap.moho", True) == expected.encode()
    print("PASS W06 nested + root permutations: all",len(expected.encode()),"source bytes retained; exact lexical comparison")
    text = raw(work/"LongTail.moho",True)
    assert text.count(b"0.12345678901234567890123456789") == 1
    before = json.loads(raw(work/"LongTail.mohoproj"))
    after = json.loads(text)
    assert before["project_data"]["start_frame"] == 7
    assert before["project_data"]["end_frame"] == 96
    before["project_data"]["end_frame"] = 120
    ls = before["layers"]
    ls[0]["name"] = "🌅 · 落日（收尾）"
    ls[0],ls[1] = ls[1],ls[0]
    nested = ls[2]["layers"]
    nested.reverse()
    a,b = nested[0]["transforms"]["translation"], after["layers"][2]["layers"][0]["transforms"]["translation"]
    assert b["when"] == [0]+list(range(7,121))
    assert len(b["val"]) == len(b["interp"]) == len(b["when"])
    for k in ("val","interp","when"):
        assert a[k][0] == b[k][0]
        del a[k]
    for n, v in enumerate(b["val"][1:]):
        x = n*10/89 if n <= 89 else 10+(n-89)*22/24
        assert isclose(v["x"]*270,x,abs_tol=1e-6)
        assert v["y"] == v["z"] == 0
    for k in ("val","interp","when"):
        del b[k]
    assert before == after
    print("PASS W06 independent 114 XY frame pairs, source start=7 length=114, unknown decimal and non-target tree intact")
    if os.getenv("MOHO_COURSE_FIXTURES"):
        from course_extract import DOCUMENTS
        for name, path, order in [
            ("Cans", ("layers",0,"layers"), [5,1,2,3,4,0]),
            ("Kusi", ("layers",0,"layers",6,"layers"), [0,2,1,3])]:
            original = Path(os.environ["MOHO_COURSE_FIXTURES"]) / (name+".moho")
            assert (original.stat().st_size,sha256(original.read_bytes()).hexdigest()) == DOCUMENTS[original.name]
            expected = reordered(raw(original).decode(), path, order)
            expected, n = re.subn(r'("end_frame"\s*:\s*)240\b',r'\g<1>264',expected)
            assert n == 1
            assert raw(work/("Private-"+name+"-order.moho"), True) == expected.encode()
            print("PASS W06",name,"pinned official ZIP unchanged; native JSON exactly moved siblings + end_frame")


def order_pixels(work, render):
    def images(name, n):
        html = work/(name+".html")
        _, svg, _ = render.extract(html)
        return dict(render.frames(html,svg,320,180,1,range(n)))
    for name,n in [("SlotSwap",96),("LongTail",114)]:
        a,b = images(name+"Target",n),images(name,n)
        assert len(a) == len(b) == n
        diff = [sum(x != y for x,y in zip(a[i],b[i])) for i in range(n)]
        assert max(diff) <= 32, (name,max(diff))
        if name == "SlotSwap":
            before = images("PaperFlight",n)
            changed = sum(b[i] != before[i] for i in range(n))
            assert changed >= 90, changed
        print("PASS W06",name,"HTML target vs reloaded",diff.count(0),"/",n,"exact; max differing BGRA bytes",max(diff))


def fractional_clocks(work):
    """Independent 1001/nominal clock oracle; keep source actions and every other field."""
    for n,display in [(24,23.976),(30,29.97),(60,59.94)]:
        for suffix, rate in [("decimal",display),("exact",n*1000/1001)]:
            label=f"Clock-{n}-{suffix}"
            source=raw(work/(label+".mohoproj"))
            result=raw(work/(label+".moho"),True)
            def token(data):
                hits=re.findall(rb'"fps"\s*:\s*([.0-9e+-]+)',data)
                assert len(hits)==1
                return hits[0]
            assert token(source)==token(result) and isclose(float(token(source)),rate,abs_tol=1e-12)
            left,right=json.loads(source),json.loads(result)
            assert left["project_data"]["end_frame"]==51
            left["project_data"]["end_frame"]=1002
            with ZipFile(work/(label+".animuse-pack")) as z:
                assert z.namelist()==["project.json"] and z.testzip() is None
                edited=json.loads(z.read("project.json"))
                assert edited["fps"]==n and edited["frameRateDenominator"]==1001
                assert edited["duration"]==1002*1001/(n*1000)
                assert [m["time"] for m in edited["markers"]]==[k*1001/(n*1000) for k in [299,1001]]
            def channels(doc):
                lookup={row["name"]:row for row in layers(doc)}
                return (lookup["锦鲤"]["transforms"]["translation"],
                        lookup["眨眼"]["switch_keys"],
                        lookup["鱼身"]["mesh"]["shapes"][2]["style"]["fill_color"],
                        doc["animated_values"]["timeline_markers"])
            xy,swap,paint,marks=channels(right)
            assert xy["when"]==list(range(1003))
            for slot,value in enumerate(xy["val"][1:]):
                assert isclose(value["x"]*135,10+135*slot/1001,abs_tol=1e-8)
                assert isclose(value["y"]*135,27*slot/1001,abs_tol=1e-8)
                assert value["z"]==xy["val"][0]["z"]
            assert marks["when"][1:]==[300,1002] and marks["val"][1:]==["转场","片尾"]
            assert swap["when"]==[0,1,300,1000,1002] and swap["val"]==["睁","睁","闭","睁","闭"]
            assert paint["when"]==[0,1,1002]
            assert [round(paint["val"][-1][k]*255) for k in "rgba"]==[3,125,151,255]
            for a,b in zip(channels(left),channels(right)):
                assert len(b["val"])==len(b["interp"])==len(b["when"])
                for field in ["when","val","interp"]:
                    assert a[field][0]==b[field][0]
                    del a[field],b[field]
            assert left==right
    print("PASS W06 Python clock proof: six 1002-frame documents, exact native FPS tokens, XY, switch, paint, markers, pack timing, non-target JSON unchanged")


def changed_geometry(input_file, output_file, source_layer, shape_count, first, last, *, tail=None):
    """Assert every unedited source field, including curved-branch metadata."""
    a = json.loads(raw(input_file))
    b = json.loads(raw(output_file,True))
    if tail is not None:
        assert b["project_data"]["end_frame"] == tail
        a["project_data"]["end_frame"] = tail
    ma,mb = [next(l["mesh"] for l in layers(doc) if l["name"]==source_layer) for doc in (a,b)]
    assert len(ma["shapes"]) == len(mb["shapes"]) == shape_count
    assert ma["shapes"] == mb["shapes"]
    changed = []
    def check_channel(x,y,slot):
        if x==y: return
        assert y["when"] == [t for t in x["when"] if t<first]+list(range(first,last+1))+[t for t in x["when"] if t>last]
        assert len(y["val"]) == len(y["interp"]) == len(y["when"])
        for t in [v for v in x["when"] if not first<=v<=last]:
            for k in ["val","interp"]:
                assert y[k][y["when"].index(t)] == x[k][x["when"].index(t)]
        changed.append(slot)
        for key in ["when","val","interp"]: x[key]=y[key]
    for i,(a_point,b_point) in enumerate(zip(ma["points"],mb["points"])):
        check_channel(a_point["position"],b_point["position"],(i,"position"))
    for i,(a_curve,b_curve) in enumerate(zip(ma["curves"],mb["curves"])):
        for j,(a_knot,b_knot) in enumerate(zip(a_curve["points"],b_curve["points"])):
            for field in ["weight_in","weight_out","offset_in","offset_out"]:
                if field in a_knot: check_channel(a_knot[field],b_knot[field],(i,j,field))
    assert a==b, (output_file.name,"unexpected native differences")
    return mb,changed


def deformation(work):
    mesh,patched=changed_geometry(work/"PaperFlight.moho",work/"AnchorDeform.moho","纸翼 · 折痕",2,1,96)
    assert patched == [(1,"position")]
    m=mesh["points"][1]["position"]["val"][37]
    assert isclose(m["x"],(305+11-480)/270,abs_tol=1e-8)
    assert isclose(m["y"],(270-(144-24))/270,abs_tol=1e-8)
    mesh,patched=changed_geometry(work/"Helio.moho",work/"CurveDeform.moho","导线",1,1,48)
    assert (0,1,"weight_in") in patched and (0,1,"offset_in") in patched
    assert all(x[0]==0 and len(x)==3 for x in patched)
    mesh,patched=changed_geometry(work/"SharedCurve.mohoproj",work/"SharedHandles.moho","光绘",2,1,48)
    assert set(patched)=={(0,1,"weight_in"),(0,1,"offset_in")}
    print("PASS W06 independent deformation: topology, styles, setup values, aliases and every unrelated native field preserved")
    return True


def deformation_pixels(work,render):
    def hashes(name,n):
        html=work/(name+".html")
        return [sha256(image).digest() for _,image in render.frames(html,render.extract(html)[1],320,180,1,range(n))]
    for before,label,n in [("PaperFlight","AnchorDeform",96),("Helio","CurveDeform",48),("SharedOriginal","SharedHandles",48)]:
        expected=hashes(label+"Target",n)
        observed=hashes(label,n)
        assert len(observed)==n and observed==expected, label
        changed={i for i,(a,b) in enumerate(zip(observed,hashes(before,n))) if a!=b}
        if label=="AnchorDeform":
            # Existing linear keys at 24 and 48 bound the inserted key at 36.
            assert changed==set(range(25,48)), (label,changed)
        else:
            assert 24 in changed and 0 not in changed, (label,changed)
        print("PASS W06 deformation",label,n,"local BGRA frames byte-identical to target,",len(changed),"differ from source")
