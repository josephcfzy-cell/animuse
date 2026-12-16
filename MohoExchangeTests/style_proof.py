"""Validate the documented Kusi source, actual inherited shape uses and raw
ZIP writeback. All third-party images and derivatives remain in scratch."""
import copy
from hashlib import sha256
import json
import os
from pathlib import Path
from zipfile import ZipFile

from course_extract import DOCUMENTS
from rail_proof import layers

UUID = "9fdea980-6b4a-46e5-ac99-27bb252bd29a"
TOKEN = "0.00625"


def raw(file, output=False):
    with ZipFile(file) as z:
        if output:
            assert z.namelist() == ["Project.mohoproj"]
        assert z.testzip() is None
        return z.read("Project.mohoproj").decode("utf-8")


def scalar_span(source, path):
    """Independent path walk. Keep source whitespace and unknown numeric
    token strings; do not serialize an object to generate the oracle."""
    decoder = json.JSONDecoder()

    def ws(i):
        while i < len(source) and source[i] in " \t\r\n":
            i += 1
        return i

    def find(i, remaining):
        i = ws(i)
        if not remaining:
            _, end = decoder.raw_decode(source, i)
            return i, end
        key = remaining[0]
        is_dict = source[i] == "{"
        assert is_dict or source[i] == "["
        i, slot = ws(i+1), 0
        while source[i] not in "}]":
            if is_dict:
                field, i = decoder.raw_decode(source, i)
                i = ws(i)
                assert source[i] == ":"
                i = ws(i+1)
            else:
                field = slot
            if field == key:
                return find(i, remaining[1:])
            _, i = decoder.raw_decode(source, i)
            i = ws(i)
            if source[i] == ",":
                i = ws(i+1)
            slot += 1
        raise AssertionError(remaining)

    return find(0, path)


def selected_width_payload(original):
    nose = json.loads(original)["layers"][0]["layers"][6]["layers"][2]
    assert nose["name"] == "nose"
    shape = nose["mesh"]["shapes"][0]
    assert shape["inherited_style_uuid"].lower() == UUID
    assert shape["style"]["define_line_width"] is False
    assert shape["style"]["line_width"] == 0.005556
    local = ("layers", 0, "layers", 6, "layers", 2, "mesh", "shapes", 0, "style")
    replacements = [
        (*scalar_span(original, local + ("define_line_width",)), "true"),
        (*scalar_span(original, local + ("line_width",)), "0.0125"),
    ]
    expected = original
    preserved = len(original.encode())
    for lo, hi, token in sorted(replacements, reverse=True):
        preserved -= len(original[lo:hi].encode())
        expected = expected[:lo] + token + expected[hi:]
    return expected, preserved


def repeated_width_payload(prior):
    nose = json.loads(prior)["layers"][0]["layers"][6]["layers"][2]
    assert nose["name"] == "nose"
    shape = nose["mesh"]["shapes"][0]
    assert shape["inherited_style_uuid"].lower() == UUID
    assert shape["style"]["define_line_width"] is True
    key = ("layers", 0, "layers", 6, "layers", 2, "mesh", "shapes", 0, "style", "line_width")
    lo, hi = scalar_span(prior, key)
    assert prior[lo:hi] == "0.0125"
    return prior[:lo] + "0.003125" + prior[hi:], len(prior.encode()) - (hi - lo)


def isolated_stroke_payload(original):
    doc = json.loads(original)
    owner, = [style for style in doc["styles"] if style["uuid"].lower() == UUID]
    assert owner["name"] == "Line1" and owner["define_line_col"] is False
    assert owner["define_line_width"] is True
    nose = doc["layers"][0]["layers"][6]["layers"][2]
    assert nose["name"] == "nose"
    shape = nose["mesh"]["shapes"][0]
    assert shape["inherited_style_uuid"].lower() == UUID
    style = shape["style"]
    assert shape["has_outline"] is True
    assert style["define_line_col"] is False and style["define_line_width"] is False
    assert style["line_color"]["when"] == [0]
    assert style["line_color"]["val"] == [{"r": 0, "g": 0, "b": 0, "a": 1}]
    key = ("layers", 0, "layers", 6, "layers", 2, "mesh", "shapes", 0, "style")
    paths = [(key + ("define_line_col",), "true"), (key + ("line_color", "val", 0, "r"), "1")]
    edits = [(*scalar_span(original, path), token) for path, token in paths]
    expected, preserved = original, len(original.encode())
    for lo, hi, token in sorted(edits, reverse=True):
        preserved -= len(original[lo:hi].encode())
        expected = expected[:lo] + token + expected[hi:]
    return expected, preserved


def solid_fill_payload(original, name="nose"):
    def locate(rows, prefix):
        for j, row in enumerate(rows):
            here = prefix + (j,)
            if row.get("name") == name and "mesh" in row:
                yield row["mesh"]["shapes"][0], here + ("mesh", "shapes", 0, "style")
            yield from locate(row.get("layers", []), here + ("layers",))

    shape_and_path, = list(locate(json.loads(original)["layers"], ("layers",)))
    shape, key = shape_and_path
    assert shape["has_fill"] is True and shape["fill_allowed"] is True
    assert shape["combo_mode"] == 0
    style = shape["style"]
    assert style["define_fill_color"] is False and style["fill_color"]["when"] == [0]
    if name == "nose":
        assert shape["inherited_style_uuid"].lower() == UUID
        assert style["define_line_width"] is False
        component = "b"
    else:
        assert name == "can6" and shape["inherited_style_name"] == shape["inherited_style2_name"] == ""
        component = "r"
    assert style["fill_color"]["val"][0][component] > 0
    spans = [(*scalar_span(original, key + ("define_fill_color",)), "true"),
             (*scalar_span(original, key + ("fill_color", "val", 0, component)), "0")]
    new, unchanged = original, len(original.encode())
    for lo, hi, token in sorted(spans, reverse=True):
        unchanged -= len(original[lo:hi].encode())
        new = new[:lo] + token + new[hi:]
    return new, unchanged, key


def can_pen_payload(original, label="Both"):
    artwork = json.loads(original)
    assert artwork["project_data"]["height"] == 720
    can = artwork["layers"][0]["layers"][0]
    assert can["name"] == "can6"
    shape = can["mesh"]["shapes"][0]
    assert shape["inherited_style_name"] == shape["inherited_style2_name"] == ""
    style = shape["style"]
    assert style["define_line_width"] is style["define_line_col"] is False
    assert style["line_width"] == 0.002989
    assert style["line_color"]["val"] == [{"r":0.27451, "g":0.196078, "b":0.003922, "a":1.0}]
    key = ("layers", 0, "layers", 0, "mesh", "shapes", 0, "style")
    spans = []
    if label in ("Color", "Both"):
        spans.extend([(*scalar_span(original, key + ("define_line_col",)), "true"),
                      (*scalar_span(original, key + ("line_color", "val", 0, "b")), "1")])
    if label in ("Width", "Both"):
        spans.extend([(*scalar_span(original, key + ("define_line_width",)), "true"),
                      (*scalar_span(original, key + ("line_width",)), "0.0125")])
    new, unchanged = original, len(original.encode())
    for lo, hi, token in sorted(spans, reverse=True):
        unchanged -= len(original[lo:hi].encode())
        new = new[:lo] + token + new[hi:]
    return new, unchanged, key


def verify_can_pen(work, source):
    assert (source.stat().st_size, sha256(source.read_bytes()).hexdigest()) == DOCUMENTS[source.name]
    for label, count in [("Color", 2), ("Width", 2), ("Both", 4)]:
        expected, kept, key = can_pen_payload(raw(source), label)
        result = work / ("Private-Moho-CanPen-" + label + ".moho")
        assert raw(result, True) == expected
        receipt = json.loads(result.with_suffix(".json").read_text())
        assert receipt["preservedJSONBytes"] == kept and receipt["changedValues"] == count
        assert not receipt["verifiedInDesktopMoho"]
    lo, hi = scalar_span(expected, key + ("line_color", "val", 0, "b"))
    assert raw(work / "Private-Moho-CanPen-Reedit.moho", True) == expected[:lo] + "0" + expected[hi:]
    expected_batch = json.loads(raw(source))
    count = 0
    for layer in expected_batch["layers"][0]["layers"]:
        for i, shape in enumerate(layer.get("mesh", {}).get("shapes", [])):
            if not shape["has_outline"]:
                continue
            swatch = shape["style"]
            swatch["define_line_width"] = swatch["define_line_col"] = True
            swatch["line_width"] = 9 / 720
            colour = swatch["line_color"]["val"][0]
            for channel, byte in zip("rgb", (70, 50, 255)):
                if round(colour[channel] * 255) != byte:
                    colour[channel] = byte / 255
            if layer["name"] == "can6" and i == 0:
                swatch["define_fill_color"] = True
                swatch["fill_color"]["val"][0]["r"] = 0
            count += 1
    assert count == 76 and json.loads(raw(work / "Private-Moho-CanPen-Batch.moho", True)) == expected_batch
    print("PASS Cans complete illustration: all 76 pens and one local fill; complete remaining JSON tree preserved")
    print(f"PASS Cans pen: only two fields per requested attribute, {kept:,} other bytes retained together, re-edit only B")


def combined_pen_payload(original):
    doc = json.loads(original)
    source = doc["layers"][0]["layers"][6]["layers"][2]
    style = source["mesh"]["shapes"][0]["style"]
    assert source["name"] == "nose" and doc["project_data"]["height"] == 1080
    assert style["define_line_col"] is style["define_line_width"] is False
    assert style["line_color"]["val"][0] == {"r":0.0,"g":0.0,"b":0.0,"a":1.0}
    key = ("layers",0,"layers",6,"layers",2,"mesh","shapes",0,"style")
    fields = {
        key + ("define_line_col",): "true",
        key + ("define_line_width",): "true",
        key + ("line_color","val",0,"r"): "1",
        key + ("line_color","val",0,"a"): repr(128/255),
        key + ("line_width",): "0.0125",
    }
    expected, retained = replace_tokens(original,fields)
    return expected, retained, key


def replace_tokens(original, fields):
    spans = [(*scalar_span(original, path), token) for path, token in fields.items()]
    expected, kept = original, len(original.encode())
    for lo, hi, token in sorted(spans, reverse=True):
        kept -= len(original[lo:hi].encode())
        expected = expected[:lo] + token + expected[hi:]
    return expected, kept


def verify_combined_pen(work, source):
    assert (source.stat().st_size, sha256(source.read_bytes()).hexdigest()) == DOCUMENTS[source.name]
    expected, retained, key = combined_pen_payload(raw(source))
    path = work / "Private-Moho-CombinedPen.moho"
    assert raw(path, True) == expected
    receipt = json.loads(path.with_suffix(".json").read_text())
    assert receipt["preservedJSONBytes"] == retained and receipt["changedValues"] == 5
    assert not receipt["verifiedInDesktopMoho"]
    repeated, _ = replace_tokens(expected, {
        key + ("line_width",): "0.003125",
        key + ("line_color","val",0,"a"): repr(224/255),
    })
    assert raw(work / "Private-Moho-CombinedPen-Reedit.moho", True) == repeated
    hand = ("layers",0,"layers",2,"mesh","shapes",5,"style")
    both, _ = replace_tokens(expected, {
        key + ("define_fill_color",): "true",
        key + ("fill_color","val",0,"b"): "0",
        hand + ("define_line_col",): "true",
        hand + ("define_line_width",): "true",
        hand + ("line_color","val",0,"b"): "1",
        hand + ("line_width",): "0.00625",
    })
    assert raw(work / "Private-Moho-CombinedPen-HandFill.moho",True) == both
    print(f"PASS Kusi combined pen: 5 source values, {retained:,} untouched bytes, 2-field re-edit, another pressure outline and an independent fill")


def exposure_payload(original, label):
    doc = json.loads(original)
    if label == "Kusi":
        key = ("layers",0,"layers",2,"mesh","curves",2)
        layer = doc["layers"][0]["layers"][2]
        assert layer["name"] == "hand 2" and layer["mesh"]["shapes"][5]["edges"]["curve"] == [2,2]
        ranges = {"start_percent":[0,0.15,0.35],"end_percent":[0,0.6,1]}
    else:
        assert label == "Cans"
        key = ("layers",0,"layers",0,"mesh","curves",10)
        layer = doc["layers"][0]["layers"][0]
        assert layer["name"] == "can6" and layer["mesh"]["shapes"][10]["edges"]["curve"] == [10]*4
        ranges = {"end_percent":[0,0.6,1]}
    curve = layer["mesh"]["curves"][key[-1]]
    mode = {"im":1,"v1":0.1,"v2":0.5,"in":1,"h":0,"s":False,"t":0}
    edits = {}
    for name, values in ranges.items():
        assert curve[name]["when"] == [0] and curve[name]["interp"] == [mode]
        assert curve[name]["val"] == ([1.1] if name == "end_percent" else [-0.1])
        for field, values in {"when":[1,25,49],"val":values,"interp":[mode]*3}.items():
            _, at = scalar_span(original,key+(name,field,0))
            edits[at] = "," + json.dumps(values,sort_keys=True,separators=(",",":"))[1:-1]
    candidate = original
    for at, text in sorted(edits.items(),reverse=True):
        candidate = candidate[:at] + text + candidate[at:]
    return candidate, len(edits), key


def verify_exposure(work, root):
    for label in ("Kusi","Cans"):
        source = root / (label + ".moho")
        assert (source.stat().st_size, sha256(source.read_bytes()).hexdigest()) == DOCUMENTS[source.name]
        original = raw(source)
        expected, count, key = exposure_payload(original,label)
        output = work / ("Private-Moho-Exposure-" + label + ".moho")
        assert raw(output, True) == expected
        receipt = json.loads(output.with_suffix(".json").read_text())
        assert receipt["preservedJSONBytes"] == len(original.encode()) and count == receipt["changedValues"]
        assert receipt["sampledFrames"] == 240 and not receipt["verifiedInDesktopMoho"]
        if label == "Kusi":
            lo, hi = scalar_span(expected, key + ("end_percent", "val", 2))
            assert raw(work / "Private-Moho-Exposure-Reedit.moho",True) == expected[:lo] + "0.75" + expected[hi:]
        print(f"PASS {label} native stroke exposure: {len(original.encode()):,} original JSON bytes untouched, {count} precise tail insertions")


def visibility_payload(original, label):
    pair = {"Kusi":(2,"hand 2",[25,37]),"Cans":(0,"can6",[13,25])}
    layer, title, keys = pair[label]
    path = ("layers",0,"layers",layer)
    row = json.loads(original)["layers"][0]["layers"][layer]
    mode = {"im":1,"v1":0.1,"v2":0.5,"in":1,"h":0,"s":False,"t":0}
    assert row["name"] == title and row["visible"] is True and row["animated_layer_effects"] is False
    gate = row["layer_effects"]["visibility"]
    assert gate["when"] == [0] and gate["val"] == [True] and gate["interp"] == [mode]
    key = path + ("layer_effects","visibility")
    lo, hi = scalar_span(original,path+("animated_layer_effects",))
    assert original[lo:hi] == "false"
    spans = [(lo,hi,"true")]
    for field, after in {"when":keys,"val":[False,True],"interp":[mode,mode]}.items():
        _, offset = scalar_span(original,key+(field,0))
        spans.append((offset,offset,"," + json.dumps(after,sort_keys=True,separators=(",",":"))[1:-1]))
    out = original
    for lo,hi,token in sorted(spans,reverse=True):
        out = out[:lo]+token+out[hi:]
    return out,key


def verify_sparse_bone_rotation(work, root):
    source = root / "combi.moho"
    assert sha256(source.read_bytes()).hexdigest() == DOCUMENTS[source.name][1]
    original = raw(source)
    address = ("layers",0,"skeleton","bones",5,"anim_angle","val",2)
    lo,hi = scalar_span(original,address)
    assert original[lo:hi] == "1.919862"
    expected = original[:lo]+"1.839862"+original[hi:]
    assert raw(work/"Private-Moho-CyclicRotation-combi.moho",True) == expected
    assert raw(work/"Private-Moho-CyclicRotation-Inverse.moho",True) == original
    for transport in ("Chat","completions","messages","responses"):
        path = work/f"Private-Moho-CyclicRotation-{transport}.moho"
        if path.is_file():
            assert raw(path,True) == expected
    print("PASS official combi sparse rotation: one scalar, original setup/signed action poses/cycle bytes retained, inverse exact")


def verify_action_endpoint(work, root):
    source = root / "Kusi.moho"
    assert sha256(source.read_bytes()).hexdigest() == DOCUMENTS[source.name][1]
    unchanged = raw(source)
    key = ("layers",0,"skeleton","bones",27,"anim_pos","actions",0,"pose","val",1,"x")
    a,b = scalar_span(unchanged,key)
    assert unchanged[a:b] == "0.136507"
    retouched = unchanged[:a]+"0.176507"+unchanged[b:]
    assert raw(work/"Private-Moho-ActionEndpoint-Kusi.moho",True) == retouched
    assert raw(work/"Private-Moho-ActionEndpoint-Restored.moho",True) == unchanged
    for mode in ("Chat","completions","messages","responses"):
        candidate = work/f"Private-Moho-ActionEndpoint-{mode}.moho"
        if candidate.is_file():
            assert raw(candidate,True) == retouched
    print("PASS official Kusi ordinary sparse clip: one exact native endpoint number, preserved setup and source action metadata, inverse exact")


def verify_smart_position(work, root):
    source = root / "combi.moho"
    assert sha256(source.read_bytes()).hexdigest() == DOCUMENTS[source.name][1]
    original = raw(source)
    k = ("layers",0,"skeleton","bones",1,"anim_pos","actions")
    patches = []
    for branch,axis,old,new in ((0,"x","-0.019785","0.060215"),(1,"y","-0.492907","-0.522907")):
        lo,hi = scalar_span(original,k+(branch,"pose","val",1,axis))
        assert original[lo:hi] == old
        patches.append((lo,hi,new))
    expected = original
    for lo,hi,new in sorted(patches,reverse=True):
        expected = expected[:lo]+new+expected[hi:]
    assert raw(work/"Private-Moho-SmartPosition-Changed.moho",True)==expected
    assert raw(work/"Private-Moho-SmartPosition-Restored.moho",True)==original
    lo,hi,new = patches[0]
    native = original[:lo]+new+original[hi:]
    for tag in ("Chat","completions","messages","responses"):
        target = work/f"Private-Moho-SmartPosition-{tag}.moho"
        if target.is_file():
            assert raw(target,True)==native
    print("PASS official combi selected signed Smart Bone XY: two numeric leaves, 840,131 bytes untouched, inverse byte-exact")


def verify_ink_edges(work, root):
    source_track = {
        "Kusi":("Kusi.moho", ("layers",0,"layers",6,"layers",2,"mesh","curves",0,"points",2,"segments_on"),"false","true"),
        "Cans":("Cans.moho", ("layers",0,"layers",0,"mesh","curves",0,"points",0,"segments_on"),"true","false"),
        "Closing":("Kusi.moho", ("layers",0,"layers",4,"mesh","curves",5,"points",6,"segments_on"),"true","false"),
    }
    kusi_target = None
    for tag,(source,address,prior,next_) in source_track.items():
        original = root / source
        assert sha256(original.read_bytes()).hexdigest() == DOCUMENTS[source][1]
        base = raw(original)
        lo,hi = scalar_span(base,address)
        assert base[lo:hi] == prior
        expected = base[:lo] + next_ + base[hi:]
        assert raw(work / f"Private-Moho-Edge-{tag}.moho",True) == expected
        assert raw(work / f"Private-Moho-Edge-{tag}-Restored.moho",True) == base
        if tag == "Kusi":
            kusi_target = expected
    for mode in ("Chat","completions","messages","responses"):
        file = work / f"Private-Moho-Edge-{mode}.moho"
        if file.is_file():
            assert raw(file,True) == kusi_target
    print("PASS Kusi/Cans edge visibility: independent original byte walk establishes one native Boolean, exact inverse")


def verify_fill_animation(work, root):
    """Prove the exact bytes outside documented RGBA leaves and insertions."""
    def rgba(hexcode):
        rgba_hex = hexcode + "FF" if len(hexcode) == 6 else hexcode
        return dict(zip("rgba", [int(rgba_hex[i:i+2], 16)/255 for i in range(0, 8, 2)]))

    def at(data, key):
        for part in key:
            data = data[part]
        return data

    def patch(original, edits):
        for left, right, inserted in sorted(edits, reverse=True):
            original = original[:left] + inserted + original[right:]
        return original

    interpolation = {"im":1, "v1":0.1, "v2":0.5, "in":1, "h":0, "s":False, "t":0}
    for file, layer in (("Kusi", ("layers",0,"layers",6,"layers",2)), ("Cans", ("layers",0,"layers",0))):
        name = file + ".moho"
        asset = root / name
        assert sha256(asset.read_bytes()).hexdigest() == DOCUMENTS[name][1]
        original = raw(asset)
        style = layer + ("mesh","shapes",0,"style")
        channel = style + ("fill_color",)
        setup = at(json.loads(original), channel)
        assert setup["when"] == [0]
        for file_name, keys in [(f"Private-Moho-FillKeys-{file}.moho", [(25,"2271AC80"),(49,"E3571900"),(73,"59A180")])] + (
            [(f"Private-Moho-FillKeys-{mode}.moho",[(25,"2271AC80"),(49,"E3571900")])
             for mode in ("Chat","completions","messages","responses")
             if (work / f"Private-Moho-FillKeys-{mode}.moho").is_file()] if file == "Cans" else []):
            edited = raw(work / file_name, True)
            tape = at(json.loads(edited),channel)
            assert tape["when"] == [0,1] + [t for t,_ in keys]
            assert tape["val"] == setup["val"]*2 + [rgba(c) for _,c in keys]
            assert tape["interp"] == setup["interp"] + [interpolation]*(1+len(keys))
            patches = [(*scalar_span(original,style+("define_fill_color",)),"true")]
            for kind in ("when","val","interp"):
                key = channel+(kind,)
                pos = scalar_span(original,key+(0,))[1]
                begin = scalar_span(edited,key+(0,))[1]
                end = scalar_span(edited,key+(len(tape[kind])-1,))[1]
                assert edited[begin] == ","
                patches.append((pos,pos,edited[begin:end]))
            assert edited == patch(original,patches)
        first = raw(work / f"Private-Moho-FillKeys-{file}.moho",True)
        repeated = raw(work / f"Private-Moho-FillKeys-{file}-Repeated.moho",True)
        actual = at(json.loads(repeated),channel)
        base_tape = at(json.loads(first),channel)
        colors = base_tape["val"].copy()
        colors[2] = rgba("2271AD80")
        colors.insert(4,rgba("CC440040"))
        assert actual["when"] == [0,1,25,49,61,73]
        assert actual["val"] == colors
        assert actual["interp"] == setup["interp"] + [interpolation]*5
        blue = channel+("val",2,"b")
        a,b = scalar_span(repeated,blue)
        edits = [(*scalar_span(first,blue),repeated[a:b])]
        for kind in ("when","val","interp"):
            key = channel+(kind,)
            pos = scalar_span(first,key+(3,))[1]
            begin = scalar_span(repeated,key+(3,))[1]
            end = scalar_span(repeated,key+(4,))[1]
            edits.append((pos,pos,repeated[begin:end]))
        assert repeated == patch(first,edits)
    print("PASS official Kusi/Cans RGBA: independent exact source splices leave setup/all other channels verbatim; one B leaf + three insertions on re-edit")


def verify_visibility(work, root):
    for label in ("Kusi","Cans"):
        source = root / (label + ".moho")
        assert (source.stat().st_size, sha256(source.read_bytes()).hexdigest()) == DOCUMENTS[source.name]
        original = raw(source)
        expected,key = visibility_payload(original,label)
        output = work / ("Private-Moho-Visibility-" + label + ".moho")
        assert raw(output,True) == expected
        receipt = json.loads(output.with_suffix(".json").read_text())
        assert receipt["preservedJSONBytes"] == len(original.encode()) - 5 and receipt["changedValues"] == 4
        assert receipt["sampledFrames"] == 240 and not receipt["verifiedInDesktopMoho"]
        if label == "Kusi":
            revised,_ = replace_tokens(expected,{key+("val",1):"true"})
            assert raw(work/"Private-Moho-Visibility-Reedit.moho",True) == revised
            cleared,_ = replace_tokens(original,{("layers",0,"layers",2,"animated_layer_effects"):"true"})
            assert raw(work/"Private-Moho-Visibility-Clear.moho",True) == cleared
            active = raw(work/"Private-Moho-Visibility-Active.moho")
            same,_ = replace_tokens(active,{key+("val",2):"true"})
            assert raw(work/"Private-Moho-Visibility-ActiveEdited.moho",True) == same
        print(f"PASS {label}: exactly one native flag change and three Bool track insertions; {receipt['preservedJSONBytes']:,} original bytes retained")


def verify(work):
    root = os.getenv("MOHO_COURSE_FIXTURES")
    if not root:
        return
    verify_can_pen(work, Path(root) / "Cans.moho")
    verify_exposure(work,Path(root))
    verify_visibility(work,Path(root))
    verify_fill_animation(work,Path(root))
    verify_ink_edges(work,Path(root))
    verify_smart_position(work,Path(root))
    verify_action_endpoint(work,Path(root))
    verify_sparse_bone_rotation(work,Path(root))
    source = Path(root) / "Kusi.moho"
    verify_combined_pen(work, source)
    assert (source.stat().st_size, sha256(source.read_bytes()).hexdigest()) == DOCUMENTS[source.name]
    original = raw(source)
    parsed = json.loads(original)
    pos, = [i for i,s in enumerate(parsed["styles"]) if s["uuid"].lower() == UUID]
    original_style = parsed["styles"][pos]
    assert original_style["name"] == "Line1" and original_style["define_line_width"] is True
    edited_file = work / "Private-Kusi-line1.moho"
    rendered = raw(edited_file,True)
    lo, hi = scalar_span(original,("styles",pos,"line_width"))
    assert original[lo:hi] == "0.004167"
    expected = original[:lo] + TOKEN + original[hi:]
    assert rendered == expected
    answer = copy.deepcopy(parsed)
    answer["styles"][pos]["line_width"] = float(TOKEN)
    assert json.loads(rendered) == answer
    receipt = json.loads((work / "Private-Kusi-line1.receipt.json").read_text())
    assert receipt["preservedJSONBytes"] == len(original.encode()) - len(original[lo:hi])
    assert receipt["changedValues"] == 1 and not receipt["verifiedInDesktopMoho"]

    linked = {}
    attachments = off = press = 0
    for l in layers(parsed):
        mesh = l.get("mesh", {})
        for j,s in enumerate(mesh.get("shapes", [])):
            if s.get("inherited_style_uuid","").lower() != UUID:
                continue
            attachments += 1
            if s.get("has_outline") is not True:
                off += 1
                continue
            assert s["style"]["define_line_width"] is False and s.get("inherited_style2_name") == ""
            linked.setdefault(l["uuid"].lower(),[]).append(j)
            refs = [k["point"] for c in set(s["edges"]["curve"]) for k in mesh["curves"][c]["points"]]
            if any(mesh["points"][ref].get("width",{}).get("val",[1]) != [1] for ref in refs):
                press += 1
    counts = json.loads((work / "Private-Kusi-line1.uses.json").read_text())
    assert counts == linked and attachments == 50 and off == 2 and press == 6
    print(f"PASS Kusi independent public ZIP/JSON width proof: {len(linked)} linked layers, "
          f"{attachments-off} stroked + {off} non-stroked users, {press} variable-pressure paths; "
          f"{receipt['preservedJSONBytes']} other original JSON bytes identical")

    # Independently reconstruct both approved copies from the source text,
    # not a reserialized object. Neither the selected primary UUID nor any
    # per-point channel may be changed by these operations.
    original_nose = ("layers", 0, "layers", 6, "layers", 2)
    nose = parsed["layers"][0]["layers"][6]["layers"][2]
    assert nose["name"] == "nose"
    shape = nose["mesh"]["shapes"][0]
    assert shape["inherited_style_uuid"].lower() == UUID
    assert shape["style"]["define_line_width"] is False
    assert shape["style"]["line_width"] == 0.005556
    local = original_nose + ("mesh", "shapes", 0, "style")
    changes = {
        ("styles", pos, "name"): '"雨墨"',
        ("styles", pos, "line_width"): TOKEN,
        local + ("define_line_width",): "true",
        local + ("line_width",): "0.004167",
    }
    held = raw(work / "Private-Moho-Local.moho", True)
    edits = [(*scalar_span(original, path), token) for path, token in changes.items()]
    expected = original
    preserved = len(original.encode())
    for lo, hi, token in sorted(edits, reverse=True):
        preserved -= len(original[lo:hi].encode())
        expected = expected[:lo] + token + expected[hi:]
    assert held == expected
    receipt = json.loads((work / "Private-Moho-Local.json").read_text())
    assert receipt["preservedJSONBytes"] == preserved and receipt["changedValues"] == 4
    lo, hi = scalar_span(held, local + ("define_line_width",))
    restored = raw(work / "Private-Moho-Restored.moho", True)
    assert restored == held[:lo] + "false" + held[hi:]
    assert len(list(layers(json.loads(restored)))) == len(list(layers(parsed)))
    print(f"PASS Kusi independent width override + rename: {preserved} other JSON bytes identical; "
          "restore changed exactly one flag, source pressure and UUID bytes unchanged")


    # Independently compare the direct numeric edit, not the existing
    # detach-and-freeze case. No source UUID, pressure channel, library
    # value, fill, key, whitespace, or opaque field may change.
    numeric = raw(work / "Private-Moho-SelectedWidth.moho", True)
    expected, preserved = selected_width_payload(original)
    assert numeric == expected
    receipt = json.loads((work / "Private-Moho-SelectedWidth.json").read_text())
    assert receipt["changedValues"] == 2 and receipt["preservedJSONBytes"] == preserved
    assert not receipt["verifiedInDesktopMoho"]
    print(f"PASS selected width 13.5 px: exactly two original JSON fields, {preserved:,} other bytes unchanged")
    repeated = raw(work / "Private-Moho-RepeatedWidth.moho", True)
    want, preserved = repeated_width_payload(numeric)
    assert repeated == want
    receipt = json.loads((work / "Private-Moho-RepeatedWidth.json").read_text())
    assert receipt["changedValues"] == 1 and receipt["preservedJSONBytes"] == preserved
    assert not receipt["verifiedInDesktopMoho"]
    lo, hi = scalar_span(repeated, local + ("define_line_width",))
    restored = raw(work / "Private-Moho-RepeatedWidth-Restored.moho", True)
    assert restored == repeated[:lo] + "false" + repeated[hi:]
    print(f"PASS re-edit 13.5→3.375 px: exactly one existing source scalar, {preserved:,} other bytes retained; restore only clears flag")
    paint, preserved = isolated_stroke_payload(original)
    assert raw(work / "Private-Moho-StrokeColor.moho", True) == paint
    receipt = json.loads((work / "Private-Moho-StrokeColor.json").read_text())
    assert receipt["changedValues"] == 2 and receipt["preservedJSONBytes"] == preserved
    assert not receipt["verifiedInDesktopMoho"]
    lo, hi = scalar_span(paint, ("styles", pos, "line_width"))
    assert raw(work / "Private-Moho-StrokeColor-AndWidth.moho", True) == paint[:lo] + TOKEN + paint[hi:]
    print(f"PASS stroke red swatch: original color flag + red scalar only; {preserved:,} bytes retained; shared width separately editable")
    fill, preserved, key = solid_fill_payload(original)
    assert raw(work / "Private-Moho-SolidFill.moho", True) == fill
    receipt = json.loads((work / "Private-Moho-SolidFill.json").read_text())
    assert receipt["changedValues"] == 2 and receipt["preservedJSONBytes"] == preserved
    assert not receipt["verifiedInDesktopMoho"]
    lo, hi = scalar_span(fill, key + ("fill_color", "val", 0, "b"))
    assert raw(work / "Private-Moho-SolidFill-Reedit.moho", True) == fill[:lo] + "1" + fill[hi:]
    lo, hi = scalar_span(fill, ("styles", pos, "line_width"))
    assert raw(work / "Private-Moho-SolidFill-AndWidth.moho", True) == fill[:lo] + TOKEN + fill[hi:]
    cans, cans_kept, _ = solid_fill_payload(raw(Path(root) / "Cans.moho"), "can6")
    assert raw(work / "Private-Moho-Cans-SolidFill.moho", True) == cans
    print(f"PASS original solid swatches: Kusi {preserved:,}, Cans {cans_kept:,} original bytes retained; exact one-field re-edit")





def pixels(work, render):
    if not os.getenv("MOHO_COURSE_FIXTURES"):
        return

    def images(name):
        path = work / ("Private-Line1-" + name + ".html")
        samples = [0,23,59,119,179,239]
        return [sha256(img).digest() for _,img in render.frames(path,render.extract(path)[1],480,270,1,samples)]

    left, target, reopened = (images(i) for i in ("Source","Target","Readback"))
    assert len(target) == 6 and target == reopened
    assert all(a != b for a,b in zip(left,target))
    print("PASS Kusi 6 SVG/librsvg renders: edited/reopened identical and all differ from original")

    held, preflight, returned = (
        work / ("Private-Moho-" + label + ".html")
        for label in ("HeldTarget", "HeldReadback", "RestoredReadback")
    )

    def picture(path):
        return [sha256(raw).digest() for _, raw in
                render.frames(path, render.extract(path)[1], 960, 540, 1, [0, 23, 59, 119, 179, 239])]

    saved = picture(held)
    assert len(saved) == 6 and saved == picture(preflight)
    restored = picture(returned)
    assert restored == picture(work / "Private-Line1-Target.html")
    assert all(a != b for a, b in zip(saved, restored))
    print("PASS nose pressure: six 960×540 librsvg frames held/reopened identical; "
          "all differ from resumed, all resumed equal uniform shared-width target")


    numeric = picture(work / "Private-Moho-SelectedWidthTarget.html")
    assert len(numeric) == 6 and numeric == picture(work / "Private-Moho-SelectedWidthReadback.html")
    assert all(a != b for a, b in zip(numeric, picture(work / "Private-Line1-Source.html")))
    print("PASS selected width 13.5 px: six 960×540 frames match exact reread, all differ from source")

    repeated = picture(work / "Private-Moho-RepeatedWidthTarget.html")
    assert len(repeated) == 6 and repeated == picture(work / "Private-Moho-RepeatedWidthReadback.html")
    assert all(a != b for a, b in zip(repeated, numeric))
    print("PASS repeated width 3.375 px: six 960×540 frames match exact reread; all differ from prior override")

    colored = picture(work / "Private-Moho-StrokeColorTarget.html")
    assert len(colored) == 6 and colored == picture(work / "Private-Moho-StrokeColorReadback.html")
    assert all(a != b for a, b in zip(colored, picture(work / "Private-Moho-StrokeColorSource.html")))
    print("PASS stroke color: six 960×540 frames match exact reread; all differ from prior color")

    local_fill = picture(work / "Private-Moho-SolidFillTarget.html")
    assert len(local_fill) == 6 and local_fill == picture(work / "Private-Moho-SolidFillReadback.html")
    assert all(a != b for a, b in zip(local_fill, picture(work / "Private-Moho-SolidFillSource.html")))
    print("PASS local fill: six 960×540 frames match exact reread; all differ from the prior fill")

    pen = picture(work / "Private-Moho-CanPenTarget.html")
    assert len(pen) == 6 and pen == picture(work / "Private-Moho-CanPenReadback.html")
    assert all(a != b for a, b in zip(pen, picture(work / "Private-Moho-CanPenSource.html")))
    print("PASS Cans pen: all six 960×540 frames changed, exact reread")

    pen = picture(work / "Private-Moho-CombinedPenTarget.html")
    assert len(pen) == 6 and pen == picture(work / "Private-Moho-CombinedPenReadback.html")
    assert all(a != b for a, b in zip(pen, picture(work / "Private-Moho-CombinedPenSource.html")))
    print("PASS Kusi combined pen: exact reread of all six RGBA + pressure width frames")

    exposure = picture(work / "Private-Moho-ExposureTarget.html")
    assert len(exposure) == 6 and exposure == picture(work / "Private-Moho-ExposureReadback.html")
    assert all(a != b for a, b in zip(exposure, picture(work / "Private-Moho-ExposureSource.html")))
    print("PASS Kusi stroke exposure: six full-frame reads match; partial line differs from source")

    def switched(name):
        path = work / ("Private-Moho-Visibility" + name + ".html")
        return [sha256(raw).digest() for _,raw in
                render.frames(path,render.extract(path)[1],960,540,1,[0,23,24,35,36,119])]
    prior, gates, reopened = (switched(name) for name in ("Source","Target","Readback"))
    assert len(gates) == 6 and gates == reopened
    assert [a != b for a,b in zip(prior,gates)] == [False,False,True,True,False,False]
    print("PASS Kusi visibility at 960×540: exact off/on boundary pixels and exact reread")


    edge_frames = [0,17,48,96,144,239]
    def read_edges(tag):
        path = work / f"Private-Moho-Edge-{tag}.html"
        return [raw for _,raw in render.frames(path,render.extract(path)[1],960,540,1,edge_frames)]
    before, predicted, actual = (read_edges(tag) for tag in ("Source","Target","Readback"))
    assert len(predicted) == 6 and predicted == actual and all(a != b for a,b in zip(before,predicted))
    assert read_edges("FillSource") == read_edges("FillTarget")
    print("PASS Kusi selected hide/show edge: six full pixel readbacks; independent dry fill comparisons exact")
