"""Independent librsvg pixels and Node playback of the reviewed exported HTML player."""
import json
import math
import random
import io
import os
import sys
from pathlib import Path
import numpy as np
from PIL import Image

sys.path.insert(0,str(Path(__file__).resolve().parents[1] / "Examples" / "Cinema"))
import render

root = Path(sys.argv[1]).resolve()
source_only = "--source-only" in sys.argv[2:]
legacy_html = "--legacy-html-skin" in sys.argv[2:]
frames = [0,29,30,59,60,72,89,90,119,120,149,150,179,180,210]
placements = [(0,0), (205,17), (410,-18)]
phases = {
    "source": [0],
    "initial": [0,0,0],
    "updated": [1,1,1],
    "detachedBefore": [1,1,1],
    "detachedAfter": [2,2,1],
}
arm = [(231,47,112),(246,131,57),(53,185,131)]
crest = [(27,200,220),(249,241,216),(27,200,220)]
gold, green = (240,182,37),(118,231,71)
cuff = (59,112,232)
ribbon = (181,146,234)
worst = count = 0
html_weighted_source = {}
html_weighted_error = 0.

def x_motion(frame, revision):
    advance = frame - [30,60,15][revision]
    if not 0 <= advance < 120:
        return 0
    return [18,32,9][revision] * min(advance,120-advance) / 60

def rgb(raw):
    return np.asarray(Image.frombytes("RGBA",(620,224),raw,"raw","BGRA").convert("RGB"))

def standalone(path):
    # setup needs a camera node for runtime mutation. The standalone SVG
    # already contains its complete camera geometry, so append an empty node.
    svg = path.read_text(encoding="utf-8")
    assert svg.count("</svg>") == 1
    render.setup(svg.replace("</svg>",'<g id="cam"/></svg>'),620,224)
    _, raw = render.frame(json.dumps([0,{}]))
    return rgb(raw)

def measure(image, color, ox, target, caption):
    global worst, count
    band = image[:, ox:ox+201]
    mask = np.all(band == np.array(color), axis=-1)
    ys, xs = np.nonzero(mask)
    assert len(xs) >= 60, (caption, color, len(xs))
    measured = (xs.mean()+ox+.5,ys.mean()+.5)
    if target is None:
        return measured
    error = math.dist(measured,target)
    worst = max(worst,error)
    count += 1
    assert error <= .85, (caption, color, measured, target, error)

def inspect(image, frame, revisions, caption, html=False):
    global html_weighted_error
    assert image.shape == (224,620,3), image.shape
    for (ox,oy), revision in zip(placements,revisions):
        travel = x_motion(frame,revision)
        expected = [
            (arm[revision], (116.5+travel/2,126)),
            (gold if frame < [72,54,99][revision] else green,(142,65.5)),
            (ribbon,(110.5,93.5+([12,18,6][revision] if frame >= 120 else 0))),
            (crest[revision], (73,64)),
        ]
        for c,(x,y) in expected:
            measure(image,c,ox,(x+ox,y+oy), (caption,frame,(ox,oy)))
        goal = (113+.75*travel+ox,158+oy)
        if not html or not legacy_html:
            measure(image,cuff,ox,goal,(caption,frame,"painted weights"))
        else:
            # The old HTML backend uses automatic weights for ordinary
            # skinned vector layers. Measure live remap against the *source
            # HTML* without advertising this path as painted-weight parity.
            measured = measure(image,cuff,ox,None,(caption,frame,"legacy HTML skin"))
            html_weighted_error = max(html_weighted_error,math.dist(measured,goal))
            if ox == 0:
                html_weighted_source[revision,frame] = measured
            else:
                x,y = html_weighted_source[revision,frame]
                measure(image,cuff,ox,(x+ox,y+oy),(caption,frame,"copied HTML skin"))

order = list(frames)
random.Random(630).shuffle(order)
snapshots = {}
checked = 0
for name,revisions in phases.items():
    if source_only and name != "source":
        continue
    folder = root / name
    html = folder / "puppet.html"
    _, svg, data = render.extract(html)
    assert data["fps"] == 120 and len(order) == 15
    actual = 0
    for frame, raw in render.frames(html,svg,620,224,1,order):
        first = rgb(raw)
        inspect(first,frame,revisions,name + " HTML",html=True)
        inspect(standalone(folder / f"{frame}.svg"),frame,revisions,name + " SVG")
        if name == "updated":
            snapshots[frame] = first
        elif name == "detachedBefore":
            assert np.array_equal(first,snapshots[frame]),("unlink changed the picture",frame)
        elif name == "detachedAfter":
            assert np.array_equal(first[:,410:],snapshots[frame][:,410:]),("detached puppet changed",frame)
        actual += 1
    assert actual == len(order)
    checked += actual
print(f"Native puppet: {checked} HTML + {checked} SVG frames, {count} independent color centers, peak error {worst:.4f}px.")
if legacy_html: print(f"Legacy HTML painted cuff differs from native painted-weight oracle by up to {html_weighted_error:.4f}px; same-path source/instance consistency checked.")


# Optional composition cross-feature test. Each instance's painted sleeve
# sees only its two local masks. Moving the source aperture must update the
# attached instance, while detachment freezes B's actual rendered pixels.
if (root / "compositeBefore").exists():
    matte_phases = [
        ("compositeBefore", [0,0,0]),
        ("compositeDetached", [0,0,0]),
        ("compositeAfter", [10,10,0]),
    ]
    matte_before = {}
    sampled = 0
    for state, shifts in matte_phases:
        folder = root / state
        html = folder / "puppet.html"
        _, svg, _ = render.extract(html)
        _, raw = next(iter(render.frames(html,svg,620,224,1,[0])))
        for kind, picture in [("HTML",rgb(raw)),("SVG",standalone(folder / "0.svg"))]:
            for (ox,oy), dx in zip(placements,shifts):
                for row in range(124+oy,129+oy):
                    for x in range(107+dx+ox,110+dx+ox):
                        assert tuple(picture[row,x]) == arm[0], (state,kind,x,row,picture[row,x])
                        sampled += 1
                    for x in range(117-dx+ox,120-dx+ox):
                        assert tuple(picture[row,x]) != arm[0], (state,kind,x,row,picture[row,x])
                        sampled += 1
            if state == "compositeBefore":
                matte_before[kind] = picture
            elif state == "compositeDetached":
                assert np.array_equal(picture,matte_before[kind]),("matte detachment changed picture",kind)
            else:
                assert np.array_equal(picture[:,410:],matte_before[kind][:,410:]),("detached matte changed",kind)
    print(f"Composited live rig: {sampled} independent native/HTML pixels; both detached regions exact.")


if (root / "overrideBefore").exists():
    # The expected native paint geometry is independent of the saved
    # override metadata. A's X is local, but its action-defined Y follows
    # source revisions until A detaches. A second instance never overrides.
    def action_y(frame, revision):
        q = frame - [30,60,15][revision]
        return [8,15,10][revision] * min(q,120-q)/60 if 0 <= q < 120 else 0
    anchors = {}
    start_count = count
    override_frames = [90,89,120]
    for state in ("overrideBefore","overrideDetached","overrideLater"):
        location = root / state
        page = location / "puppet.html"
        _, svg, _ = render.extract(page)
        for frame, raw in render.frames(page,svg,620,224,1,override_frames):
            for mode, picture in [("HTML",rgb(raw)),("SVG",standalone(location / f"{frame}.svg"))]:
                for slot, (ox,oy) in enumerate(placements):
                    revision = 2 if (state == "overrideLater" and slot != 1) else 1
                    dx = (-14 if frame == 89 else -20) if slot == 1 else x_motion(frame,revision)
                    dy = action_y(frame,revision)
                    measure(picture,cuff,ox,(113+.75*dx+ox,158+.75*dy+oy),
                            (mode,state,frame,"painted local vs inherited motion"))
                key = (mode,frame)
                if state == "overrideBefore":
                    anchors[key] = picture
                elif state == "overrideDetached":
                    assert np.array_equal(picture,anchors[key]),("local override detach changed picture",key)
                else:
                    assert np.array_equal(picture[:,205:405],anchors[key][:,205:405]),(
                        "later source edits changed detached override pixels",key)
    print(f"Instance channels: {count-start_count} independent local-X/inherited-Y centers; detached pictures and later A region exact.")


if (root / "layerOverrideBefore").exists():
    start_count = count
    saved = {}
    for state in ("layerOverrideBefore","layerOverrideDetached","layerOverrideLater"):
        folder = root / state
        page = folder / "puppet.html"
        _, svg, _ = render.extract(page)
        for f, raw in render.frames(page,svg,620,224,1,[90,89,120]):
            for kind, picture in [("HTML",rgb(raw)),("SVG",standalone(folder / f"{f}.svg"))]:
                for i,(ox,oy) in enumerate(placements):
                    rev = 2 if (state == "layerOverrideLater" and i != 1) else 1
                    q = f - [30,60,15][rev]
                    action = min(q,120-q)/60 if 0 <= q < 120 else 0
                    x = ((-7 if f == 89 else -13) if i == 1 else [14,22,6][rev]*action)
                    y = [7,13,3][rev]*action
                    measure(picture,crest[rev],ox,(73+x+ox,64+y+oy),(state,kind,f,"private layer/action code"))
                key = (kind,f)
                if state == "layerOverrideBefore":
                    saved[key] = picture
                elif state == "layerOverrideDetached":
                    assert np.array_equal(picture,saved[key]),("image changes at layer override detach",key)
                else:
                    assert np.array_equal(picture[:,205:405],saved[key][:,205:405]),(
                        "changed source image leaks into detached region",key)
    print(f"Instance layer tracks: {count-start_count} decoded PNG centers; detached frame and later A region exact.")


if (root / "stepsBefore").exists():
    start_count = count
    saved = {}
    visibility_samples = 0
    for state in ("stepsBefore","stepsDetached","stepsLater"):
        location = root / state
        page = location / "puppet.html"
        _, svg, _ = render.extract(page)
        for f, raw in render.frames(page,svg,620,224,1,[100,90,69,119,70,95]):
            q = f-30
            shift = 10*min(q,120-q)/60
            for mode,picture in [("HTML",rgb(raw)),("SVG",standalone(location / f"{f}.svg"))]:
                for slot,(ox,oy) in enumerate(placements):
                    if slot == 1:
                        selected_green = f in (69,95,100,119)
                        show_crest = f in (70,90,95,119)
                        shade = crest[1]
                    else:
                        selected_green = not 40 <= q < 80
                        if state == "stepsLater":
                            selected_green = not selected_green
                        show_crest = state == "stepsLater" or f < 72 or f >= 113
                        shade = crest[2] if state == "stepsLater" else crest[1]
                    face = green if selected_green else gold
                    measure(picture,face,ox,(142+shift+ox,65.5+oy),(state,mode,f,slot,"Switch step"))
                    other = np.array(gold if selected_green else green)
                    zone = picture[54+oy:77+oy,128+ox:169+ox]
                    assert not np.any(np.all(zone == other,axis=-1)),(state,mode,f,slot,"hidden original leaked")
                    badge = picture[62+oy:67+oy,70+ox:76+ox]
                    matches = np.all(badge == np.array(shade),axis=-1)
                    assert np.all(matches) if show_crest else not np.any(matches),(state,mode,f,slot,"visibility step")
                    visibility_samples += matches.size
                pair = (mode,f)
                if state == "stepsBefore":
                    saved[pair] = picture
                elif state == "stepsDetached":
                    assert np.array_equal(picture,saved[pair]),("step detach changes frame",pair)
                else:
                    assert np.array_equal(picture[:,205:405],saved[pair][:,205:405]),("detached steps follow source",pair)
    print(f"Instance visibility/Switch: {count-start_count} independent drawing centers, {visibility_samples} stepped badge pixels; no detach jump.")


# The new physical frame after each timeline splice matches independently
# rendered SVG pixels from the intended surviving/held source frame.
ripple_pixels = 0
for state in ("stepsRigInsert","stepsRigDelete","stepsRigJoin"):
    folder = root / state
    if not folder.exists():
        continue
    for new in sorted(folder.glob("new-*.svg")):
        old = folder / new.name.replace("new-", "old-")
        rendered = standalone(new)
        before = standalone(old)
        for ox, oy in placements:
            # All three disjoint views: the true visibility bitmap, late face
            # cel, and the front/side alternate rig color swatch.
            x = slice(67+ox,179+ox)
            y = slice(56+oy,88+oy)
            block = rendered[y,x]
            assert np.array_equal(block,before[y,x]), ("rig ripple pixels",state,new.name,ox)
            ripple_pixels += block.shape[0]*block.shape[1]
if ripple_pixels:
    print(f"Cross-cut live rigs: {ripple_pixels} exact decoded SVG pixels covering visibility, Switch and alternate rig across insert/delete.")


if (root / "pointOverrideBase").exists():
    cases = ["pointOverrideBase","pointOverrideEdited","pointOverrideDetached","pointOverrideLater"]
    target = np.array([86,85,255],dtype=np.uint8)
    point_pictures = {}
    for name in cases:
        folder = root / name
        path = folder / "puppet.html"
        _, svg, _ = render.extract(path)
        for frame, raw in render.frames(path,svg,620,224,1,[120,0,60]):
            for mode, picture in [("HTML",rgb(raw)),("SVG",standalone(folder / f"{frame}.svg"))]:
                point_pictures[name,mode,frame] = picture
                for slot,(ox,oy) in enumerate(placements):
                    # The analytically known original right edge is at most
                    # 140 pixels (148 after changing the source). A alone has
                    # a +24 px top corner. This rectangle lies strictly within
                    # its extended fill at all tested times, not on an AA edge.
                    block = picture[21+oy:24+oy,149+ox:153+ox]
                    painted = np.all(block == target,axis=2)
                    assert np.all(painted) if slot == 1 and name != cases[0] else not np.any(painted), (
                        "owned anchor pixel",name,mode,frame,slot,block.tolist())
    for mode in ["HTML","SVG"]:
        for frame in [0,60,120]:
            ref = point_pictures[cases[1],mode,frame][:,205:405]
            assert np.array_equal(point_pictures[cases[2],mode,frame][:,205:405],ref), ("detach moves private anchor",mode,frame)
            assert np.array_equal(point_pictures[cases[3],mode,frame][:,205:405],ref), ("detached anchor follows new source key",mode,frame)
    print("Instance anchor controls: 864 analytic HTML/SVG color samples; detached A region exact after a new source key.")

if (root / "pointAnimated").exists():
    # A single moving corner makes a trapezoid. Derive the original motion
    # and local ease analytically, then sample both sides of the moving edge
    # well outside the rasterizer AA band. No Swift projection data is read.
    point_cases = ["pointAnimated","pointAnimatedDetached","pointAnimatedLater"]
    target = np.array([86,85,255],dtype=np.uint8)
    order = [60,35,75,0,91,120,36,30,45]
    locked, tested, inside, outside = {}, 0, 0, 0
    for name in point_cases:
        folder = root / name
        path = folder / "puppet.html"
        _, svg, _ = render.extract(path)
        for frame, raw in render.frames(path,svg,620,224,1,order):
            u = frame/120.
            phase = 4*u**3 if u < .5 else 1-4*(1-u)**3
            for mode, picture in [("HTML",rgb(raw)),("SVG",standalone(folder / f"{frame}.svg"))]:
                for slot,(ox,oy) in enumerate(placements):
                    upper = 134.+6.*phase
                    y0 = 20.
                    if slot == 1:
                        upper += 48*min(phase,1-phase)
                    elif name == point_cases[2]:
                        upper += 5*phase
                        y0 += phase
                    for y in [23,25,28,31,34,37,40]:
                        edge = 134+(upper-134)*(42-(y+.5))/(42-y0)
                        for x in range(119,164):
                            if abs(x+.5-edge)<2.5:
                                continue
                            actual = np.array_equal(picture[y+oy,x+ox],target)
                            expected = x+.5<edge
                            assert expected == actual, ("animated corner",name,frame,mode,slot,x,y,edge,picture[y+oy,x+ox])
                            tested += 1
                            inside += int(expected)
                            outside += int(not expected)
                region = picture[:,205:405]
                if name == point_cases[0]:
                    locked[frame,mode] = region.copy()
                else:
                    assert np.array_equal(region,locked[frame,mode]), ("animated detach jump",name,mode,frame)
    assert len(locked) == 2*len(order) and inside and outside
    print(f"Keyed node motion: {tested} independent HTML/SVG inside/outside probes over {len(locked)*3} pictures; detached A exact.")

def browser_frames(path, order, executable):
    if not executable:
        return {}
    from playwright.sync_api import sync_playwright
    result, errors = {}, []
    with sync_playwright() as session:
        browser = session.chromium.launch(executable_path=executable,headless=True,
                                           args=["--disable-gpu","--disable-dev-shm-usage"])
        page = browser.new_page(viewport={"width":620,"height":224},offline=True)
        page.on("pageerror", lambda err: errors.append(str(err)))
        page.goto(path.as_uri())
        for frame in order:
            page.evaluate("""frame => {
                document.getElementById('play').style.display='none';
                window.Animuse.render(frame);
            }""",frame)
            result[frame] = np.array(Image.open(io.BytesIO(page.screenshot())).convert("RGB"))
        browser.close()
    assert not errors, errors
    return result


if not source_only:
    browser_path = os.environ.get("RIG_REF_BROWSER")
    assert (root / "handles").is_dir()
    # Analytic Bezier edges. Uniform X coordinates make u=(x-X0)/width
    # exact even though the two cubic controls move in opposite directions
    # with different beats. Never parse Swift geometry or frame coordinates.
    order = [60,15,90,0,120,30,75,45,105]
    tests = ("handles","handlesDetached","handlesLater")
    samples = swapped = missing = 0
    expected_frames = {}
    for name in tests:
        folder = root / name
        page = folder / "puppet.html"
        _,svg,_ = render.extract(page)
        screenshots = browser_frames(page,order,browser_path)
        for frame,raw in render.frames(page,svg,620,224,1,order):
            f = frame/120
            ease = 4*f**3 if f < .5 else 1 - 4*(1-f)**3
            pictures = [("HTML",rgb(raw)),("SVG",standalone(folder / f"{frame}.svg"))]
            if browser_path:
                pictures.append(("Chromium",screenshots[frame]))
            for mode,pic in pictures:
                for index,(ox,oy) in enumerate(placements):
                    a = index == 1
                    late = not a and name == "handlesLater"
                    c1 = 41 + 8*ease
                    c2 = 41 + (16 if late else -6)*ease
                    q = 40 + (-12 if late else 10)*ease
                    outgoing = -48*min(ease,1-ease) if a else 0
                    incoming = 22*min(16*ease,(1-ease)*16/15) if a else 0
                    quad = (6-60*ease if ease < .5 else -48*(1-ease)) if a else 0
                    for cubic,color,x0,w in [(True,[225,83,255],10,78),(False,[255,186,77],104,82)]:
                        x = np.arange(x0+4,x0+w-4)
                        y = np.arange(21,68)[:,None]
                        u = (x+.5-x0)/w
                        v = 1-u
                        if cubic:
                            fixed = 41*v**3 + (44 if a else 41)*u**3 + 3*v*v*u*c1 + 3*v*u*u*c2
                            curve = fixed + 3*v*v*u*outgoing + 3*v*u*u*incoming
                            wrong = fixed + 3*v*v*u*incoming + 3*v*u*u*outgoing
                        else:
                            fixed = 40*(v*v+u*u) + 2*v*u*q
                            curve = fixed + 2*v*u*quad
                        # Stay clear of antialiasing and polygon flattening.
                        clear = np.abs(y+.5-curve) > 2.0
                        inside = y+.5 > curve
                        rgb_pixels = pic[oy+y,ox+x]
                        painted = np.all(rgb_pixels == np.array(color),axis=-1)
                        errors = np.argwhere(clear & (painted != inside))
                        if errors.size:
                            j,i = errors[0]
                            raise AssertionError(("private handle",name,mode,frame,index,cubic,x[i],y[j,0],
                                                  curve[i],rgb_pixels[j,i].tolist()))
                        samples += int(clear.sum())
                        if a:
                            missing += int(np.sum(clear & ((y+.5 > fixed) != inside)))
                            if cubic:
                                swapped += int(np.sum(clear & ((y+.5 > wrong) != inside)))
                take = pic[:,205:405]
                if name == tests[0]:
                    expected_frames[mode,frame] = take.copy()
                else:
                    assert np.array_equal(take,expected_frames[mode,frame]),("handle detach jump",mode,name,frame)
    assert len(expected_frames) == (3 if browser_path else 2)*len(order) and missing > 100 and swapped > 100,(missing,swapped)
    methods = "HTML/SVG/Chromium" if browser_path else "HTML/SVG"
    print(f"Private Bezier handles: {samples} analytic {methods} probes across {len(expected_frames)*3} pictures; "
          f"{missing} discriminate missing controls, {swapped} discriminate swapped C1/C2; detached region exact.")
