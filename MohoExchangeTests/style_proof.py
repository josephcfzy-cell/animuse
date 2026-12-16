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


def verify(work):
    root = os.getenv("MOHO_COURSE_FIXTURES")
    if not root:
        return
    source = Path(root) / "Kusi.moho"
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
