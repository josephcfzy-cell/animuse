"""Independent alpha/matte oracle. Includes the optional reviewed StudioChat archive."""
from pathlib import Path
import io, json, sys, zipfile
from PIL import Image
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Examples" / "Cinema"))
import render

root = Path(sys.argv[1]).resolve()
mode = "--controller" in sys.argv
frames = {"MemberFill":range(24)} if mode else {"member-fill":range(24), "member-ink":[0,12,23], "member-both":[0,12,23]}
if mode:
    frames["RawCollection"] = [0,6,12,18,23]
    with zipfile.ZipFile(root/"RawCollection.animuse-pack") as z:
        assert not z.testzip()
        project = json.loads(z.read("project.json"))
        g = next(x for x in project["layers"] if x["name"]=="双窗")
        assert g["memberMask"]["rules"][0]["role"] == "groupAddHidden"
    assert "叶丛:组轮廓隐加" in (root/"RawCollection.txt").read_text()
    assert json.loads((root/"RawCollection.receipt.json").read_text())["tools"] == ["group_mask_members"]
    with zipfile.ZipFile(root/"MemberFill.animuse-pack") as z:
        assert not z.testzip()
        layers = json.loads(z.read(next(x for x in z.namelist() if x.endswith((".animuse",".json")) and "layers" in json.loads(z.read(x)))))["layers"]
    folder = next(x for x in layers if x["name"]=="双窗")
    art = next(x for x in layers if x["name"]=="日光")
    assert len(folder["memberMask"]["rules"]) == 2
    assert all(x["excludeStrokes"] for x in folder["memberMask"]["rules"])
    assert [x.get("excludeStrokes") for x in art["maskStack"]] == [True,None]
    assert "beginsProduct" not in json.dumps(layers)
    receipt = (root/"MemberFill.receipt.json").read_text()
    assert "mask_stack" in receipt and "group_mask_members" in receipt
    assert "左扇:隐加:排除描边" in (root/"MemberFill.txt").read_text()
if not mode:
    for op in ("groupAddHidden","groupSubtract","groupReplaceHidden"):
        frames["raw-"+op] = [0,6,12,18,23]
checks = 0
def oracle(name,f,x,y):
    if name.startswith("raw-"):
        # Local alpha .5 on each direct source, with .75 in the overlap.
        # Group transform applies; its cosmetic opacity does not.
        x -= f
        value = 1 - (0.5 if 16<=x<68 else 1)*(0.5 if 44<=x<96 else 1)
        if name=="raw-groupSubtract": value = 1 - value
        a = round(255*value)
        return a,0,0,a
    if name == "RawCollection":
        if y==48:
            if x == 28+f: return 255,0,0,255
            if x == 116: return 128,0,0,128
            if x in (0,157): return 0,0,0,0
        return None
    left = 16+f<=x<60+f
    right = 100<=x<144
    a = 1.0 if left else (0.5 if right else 0.0)
    b = 0.5 if 12<=x<44 else (1.0 if 56<=x<112 else 0.0)
    if name in ("member-fill","MemberFill"):
        return round(255*a*b),0,0,round(255*a*b)
    if name == "member-ink":
        # The real green ink sits underneath, including areas which should
        # never be admitting red artwork. Sample away from corner antialias.
        if y == 28 and x == 14+f: return 58,187,68,255
        if y == 28 and x == 98: return 29,94,34,128
    if name == "member-both":
        if y == 20 and x in (14+f,98): return 0,0,0,0
        if y == 66 and x == 14+f: return 0,0,255,255
        if y == 66 and x == 98: return 0,0,128,128
    return None

for name, sequence in frames.items():
    html = root/(name+".html")
    _,svg,data = render.extract(html)
    width,height = data["w"],data["h"]
    assert (width,height) == (160,96)
    seen = []
    for f, pixels in render.frames(html,svg,width,height,1,list(sequence)):
        seen.append(f)
        static = (root/f"{name}-{f}.svg").read_text().replace("<defs>",'<g id="cam"/><defs>',1)
        render.setup(static,width,height)
        _,still = render.frame(json.dumps([f,{}]))
        for label, buf in [("HTML",pixels),("SVG",still)]:
            image = Image.frombytes("RGBA",(width,height),buf,"raw","BGRA")
            for y in range(height):
                for x in range(width):
                    expected = oracle(name,f,x,y)
                    if expected is None: continue
                    actual = image.getpixel((x,y))
                    assert all(abs(a-b)<=2 for a,b in zip(actual,expected)),(label,name,f,x,y,actual,expected)
                    checks += 1
        if name in ("member-fill","MemberFill") or name.startswith("raw-"): assert pixels == still, (name,f)
    assert seen == list(sequence)
print("L09 " + ("AI-OUTPUT" if mode else "OUTPUT") + ":", sum(map(len,frames.values())), "frames per renderer;", checks,
      "independent premultiplied pixel comparisons; animated JS and standalone SVG, dual union and stroke exclusion")
