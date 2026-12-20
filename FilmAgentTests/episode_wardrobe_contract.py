"""Source wiring and independent paint/numbered-header oracle, not Swift execution."""
from copy import deepcopy
from pathlib import Path
import re

root = Path(__file__).resolve().parents[1]
art = (root / "Animuse/App/DirectorArt.swift").read_text(encoding="utf-8")
story = (root / "Animuse/App/FilmAgentStory.swift").read_text(encoding="utf-8")
wardrobe = art.split("enum DirectorWardrobe",1)[1].split("enum DirectorPartLayout",1)[0]
plan = story.split("struct FilmEpisodePlan",1)[1].split("enum FilmEpisodeCastStore",1)[0]
for needle in (
    "DirectorPartLayout.owners[label] != nil",
    "sources[i].hiddenInk == nil,sources[i].frontMouths == nil",
    "shape.gradient==nil,shape.paintStyle==nil,shape.styleLinks==nil",
    "shape.strokeHex==nil,shape.strokeWidth.isFinite,shape.strokeWidth>=0",
    "shape.liquidMode == .normal",
    "DirectorCelPaint.rgb(shape.fillHex) == DirectorCelPaint.rgb(colour)",
    "art.shapes[index].fillHex = edit.to",
    "proof.fillHex = original.fillHex",
    "guard proof == original",
    "requirePalette(_ colors",
    "let primary = try repaint(parts",
    "variants[view] = try repaint",
):
    assert needle in wardrobe, needle
assert '"头",' not in wardrobe.split("static let layers",1)[1].split("private static",1)[0]
palette_check = wardrobe.split("static func requirePalette(",1)[1].split("static func apply(",1)[0]
assert palette_check.index("guard !colors.isEmpty else { return }") < palette_check.index("try DirectorPartLayout.check(parts)")
assert "try certifiedIndex(name,swatch:colour" in palette_check
assert "DirectorWardrobe.header(row)" in plan and "rawLines.dropFirst(bodyStart)" in plan
assert "wardrobe:wardrobe[n-1]" in plan and "wardrobe.keys.allSatisfy(output.indices.contains)" in plan
assert story.count("try DirectorWardrobe.requirePalette(palette,in:") == 3

allowed = {"披风","外衣","衣领","腰封","裙摆","远袖","远袖口","近袖","近袖口","远裤腿","近裤腿"}
claim = re.compile(r"^\s*第[^\s：:]{1,8}集\s*换装\s*[:：]")
header = re.compile(r"^第([1-9][0-9]?)集换装：([^｜]+)｜([^\s]+) (#[0-9a-fA-F]{6})\s*→\s*(#[0-9a-fA-F]{6})$")
class Invalid(Exception):
    pass

def plan_headers(text, n):
    untouched = []
    parsed = {}
    for line in text.splitlines():
        if claim.match(line):
            if untouched or not (m := header.fullmatch(line)) or len(parsed) == 4:
                raise Invalid
            i = int(m[1])
            if not 2 <= i <= n or i in parsed or m[3] not in allowed or m[4].upper() == m[5].upper():
                raise Invalid
            parsed[i] = tuple(m[x] for x in range(2,6))
        elif line or untouched:
            untouched.append(line)
    return parsed, "\n".join(untouched)

def rect(colour, **metadata):
    return dict(fill=colour, points=[(0,0),(3,0),(3,4),(0,4)], closed=True,
                style=None, opacity=1, **metadata)

def change(bank, part, before, after):
    if part not in allowed or before==after:
        raise Invalid
    result = deepcopy(bank)
    for view in result:
        if part not in view or not view[part]:
            raise Invalid
        for contour in view[part]:
            if contour["fill"].upper()!=before or contour["style"] or contour["opacity"]!=1:
                raise Invalid
            contour["fill"] = after
    return result

def refuses(fn):
    try:
        fn()
    except Invalid:
        return
    raise AssertionError("invalid/ambiguous wardrobe change accepted")

header2 = "第2集换装：林舟｜外衣 #AABBCC → #445566"
header3 = "第3集换装：林舟｜披风 #445566 → #112233"
story_in = "第一章 前奏\n水里有一条船。\n第二章 上岸\n他说：“下一集换装吧。”\n第三章 归来\n潮水退了。"
by_episode, body = plan_headers(header3+"\n"+header2+"\n\n"+story_in,3)
assert by_episode[2] == ("林舟","外衣","#AABBCC","#445566")
assert body == story_in and len(by_episode)==2
refuses(lambda: plan_headers(story_in+"\n"+header2,3))
refuses(lambda: plan_headers(header2+"\n"+header2+"\n"+story_in,3))
refuses(lambda: plan_headers(header3+"\n"+story_in,2))
refuses(lambda: plan_headers(header2.replace("外衣","头")+"\n"+story_in,3))

A = [dict(外衣=[rect("#AABBCC")],近臂=[rect("#AABBCC")],头=[rect("#AABBCC",front_mouth=list(range(4)))])
     for _ in range(3)]
accepted = deepcopy(A)
B = change(A,"外衣","#AABBCC","#445566")
assert A == accepted and all(v["外衣"][0]["fill"]=="#445566" for v in B)
assert all(b["头"]==a["头"] and b["近臂"]==a["近臂"] and b["外衣"][0]["points"]==a["外衣"][0]["points"]
           for a,b in zip(A,B))
refuses(lambda: change(A,"近臂","#AABBCC","#445566"))
mixed = deepcopy(A)
mixed[1]["外衣"].append(rect("#445566"))
refuses(lambda: change(mixed,"外衣","#AABBCC","#445566"))
stale = deepcopy(A)
stale[2]["外衣"][0]["fill"]="#112233"
refuses(lambda: change(stale,"外衣","#AABBCC","#445566"))
gradient = deepcopy(A)
gradient[0]["外衣"][0]["style"]="Gradient"
refuses(lambda: change(gradient,"外衣","#AABBCC","#445566"))
assert A == accepted
print("PASS source/reference only: addressed header isolation, detached uniform cloth repaint, immutable shared skin/front-mouth geometry, ambiguous/incompatible rollback.")
