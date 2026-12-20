#!/usr/bin/env python3
"""Cross-view regression for source call order and an independent paint fixture.

This never executes Swift, runs a provider, or rates finished picture quality.
"""
import json
from math import hypot
from collections import Counter
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]
art = (ROOT / "NativeTests/OriginalArtAcceptanceFixtures.swift").read_text()
app = (ROOT / "Animuse/App/AppModel+FilmAgent.swift").read_text()
service = (ROOT / "Animuse/App/ProductionAgent.swift").read_text()
stage = (ROOT / "Animuse/App/DirectorStage.swift").read_text()
runner = (ROOT / "AppleAcceptance/run.py").read_text()

def section(source, start, end):
    return source.split(start, 1)[1].split(end, 1)[0]

def ordered(source, *fragments):
    for fragment in fragments:
        _, delimiter, source = source.partition(fragment)
        assert delimiter, fragment

film = section(app, "private func makeConversationFilm(", "\nstruct FilmSeriesProgress")
# Saved on-device work and exact approved voice continuation are different
# entrances. Neither can jump past the shared art branch to paid TTS.
ordered(film, "let controls = FilmAgentStory.productionControls(",
        "if let dubbing {\n", "script = dubbing.script",
        "if let saved {\n", "board = saved.board", "else if let resume {\n",
        "board = resume.board", "try requireOriginalCastInk(script.sources,angles:script.actorAngles)",
        "var film = try await worker.compile(script", "try await synthesizeApproved(",
        "createDocument(film,carryingChat:true)", "startExport(options:options)")
ordered(film, "let previous = protectedView ?? bank[view.angle] ?? resume?.actorAngles[view]",
        "let candidate=previous.flatMap", "if let matched=candidate,",
        "DirectorDrawing.requireOriginalViewIdentity(", "drawing = matched",
        "hold?.actorAngles[view] = nil", "client.drawActorAngle(",
        "bank[view.angle] = drawing", "checkpointActor()")
ordered(film, "func requireOriginalCastInk(", "guard board.originalLook != nil",
        "Set(angles.keys) == board.actorViews", "DirectorDrawing.requireOriginalArtQuality(parts)",
        "validateAngle(art,against:parts)",
        "checkOtherView(art,other:angles[opposite])",
        "requireOriginalViewIdentity(art,against:parts,angle:view.angle,pairedTurn:paired)")
ordered(film, "let findings = try await inspect(film)", "var approvedAngles:",
        "existingAngles:approvedAngles", "revisedSources[i] = .drawing(art.parts)",
        "try requireOriginalCastInk(revisedSources,angles:revisedAngles)",
        "script.actorAngles = revisedAngles", "voiceScript.actorAngles = revisedAngles",
        "film = try await worker.compile(script", "let second = try await inspect(film",
        "progress?.visualPassed = true")
native = section(stage, "private static func installActorAngles(", "private static func angleBridge(")
ordered(native, "Set(art.keys) == views", "try anchor.validateAngle(drawing,against:parts)", "var rig = try install(")
angle_request = section(service, "func drawActorAngle(", "func redrawOriginalActor(")
ordered(angle_request, "func validateAngleInk(", "validateAngle(parts,against:original)",
        "requireOriginalViewIdentity(parts,against:original,angle:view.angle,pairedTurn:paired)")
ordered(angle_request, "func take(_ drawing:DirectorDrawing)", "declaresEyeGroups",
        "throw DirectionFailure(", "return view.angle == .back")
assert "validate:{ try validateAngleInk(takeFront($0)) }" in angle_request
assert "validate:{ try validateAngleInk(take($0)) }" in angle_request

for name in ("testDirectionalFinishKeepsTheDrawingAndDoesNotStackOnResume",
             "testPropValueContrastMustBelongToAdjoiningPlanesOnTheSubject",
             "testOriginalViewsKeepPaintedIdentityThroughNativeAngleSwitchAndReopen",
             "testOriginalCrossViewRejectsCoveredEyesWrongActorAndHiddenPalette"):
    assert '    func ' + name + '() throws {' in art
    assert name in section(runner, "EXTRA = PRODUCTION", "\ndef ")
    assert name not in section(runner, "PRODUCTION = tuple", "EXTRA = PRODUCTION")

# Independently evaluate closed Béziers via bounded de Casteljau flattening.
# The output is actual top pigment, not declared layers or trust in metadata.
def contour(path):
    words = iter(path.split())
    ink = next(words)
    points = []
    def point():
        return (float(next(words)), float(next(words)))
    for command in words:
        if command in "ML":
            points.append(point())
        elif command in "QC":
            controls = [points[-1]] + [point() for _ in range(2 + (command == "C"))]
            for i in range(1, 21):
                t = i / 20
                row = controls
                while len(row) > 1:
                    row = [((1-t)*a[0]+t*b[0], (1-t)*a[1]+t*b[1]) for a,b in zip(row,row[1:])]
                points.append(row[0])
        else:
            assert command == "Z"
    return ink, points

def contains(ring, x, y):
    winding = 0
    for (ax, ay), (bx, by) in zip(ring[-1:]+ring[:-1], ring):
        if (ay <= y < by) or (by <= y < ay):
            if ax + (bx-ax)*(y-ay)/(by-ay) > x:
                winding += (by > ay) * 2 - 1
    return winding != 0

def visible(paths, x, y):
    for ink, ring in reversed(paths):
        if contains(ring, x, y):
            return ink
    return None

body = json.loads(re.search(r'static let character = #"""(.*?)"""#', art, re.S).group(1))
body = {piece["part"]: piece["paths"] for piece in body["pieces"]}
def authored(name):
    return re.findall(r'"([0-9A-F]{6} [MLQCZ0-9 -]+)"',
                      section(art, f"private var {name}:[String] {{[", "\n    ]}"))

front = authored("frontHead")
rear = authored("rearHead")
assert len(front) == len(rear) == len(body["头"]) == 11
assert not (set(front) & set(rear) & set(body["头"]))
front_eyes = ((-23,-398), (28,-398))
rear_eyes = [visible(list(map(contour,rear)),*p) for p in front_eyes]
assert all(pigment in {"273B53","324A66","455E78"} for pigment in rear_eyes)
front_inks = list(map(contour,front))
hidden_ink = contour("D2A77E M -45 -420 L 44 -420 L 44 -390 L -45 -390 Z")
for xy in front_eyes:
    assert visible(front_inks,*xy) == "1A273B", xy
    assert visible(front_inks+[hidden_ink],*xy) == "D2A77E", xy
coat = list(map(contour,body["躯干"]))
cover = contour("952C18 M -68 -332 Q -45 -357 -14 -355 L 24 -357 Q 61 -346 66 -323 L 82 -160 Q 21 -133 -66 -160 L -79 -224 Z")
points = [(x,y) for x in range(-45,52,6) for y in range(-315,-177,6)]
old = Counter(visible(coat,*p) for p in points)
covered = Counter(visible(coat+[cover],*p) for p in points)
assert old["952C18"] == 0
assert covered["952C18"] >= len(points)*.94, covered
print(f"original view fixtures and source route: 2 eyes, {sum(old.values())} coat samples; native tests not executed")

# A separate reference in *actor coordinates*. The shader stores a unit
# axis in local box coordinates, so check both orderings on real contours.
drawing = (ROOT / "Animuse/App/DirectorArt.swift").read_text()
ordered(drawing, "static func finishMaterials(", "case .diffuse: return (parts,0)",
        "DirectorPartLayout.owners[part.joint] != nil", "$0.art==part.art", "DirectorWardrobe.layers",
        "front.layer==label", "hits[slot].count>=60", "let contrast=",
        "Vec2(key.x*b.width,key.y*b.height)", "let projections=", "let edge=",
        "gradient=Gradient(stops:", "result[i]=part.withArt(art)")
ordered(film, "func finishCast(", "!board.needsHandoff", "worker.finishMaterials(parts",
        "worker.finishMaterials(drawing", "requireOriginalCastInk(candidate,angles:next,only:i)",
        "catch is DirectionFailure", "continue", "result=candidate",
        "try requireOriginalCastInk(script.sources", "let finish=try await finishCast(",
        "voiceScript.actorAngles=finish.angles", "progress?.visualPassed=false",
        "let cachedVisualApproved = !rebuiltProductionSet && !finish.changed",
        "try requireOriginalCastInk(revisedSources", "let retake=try await finishCast(",
        "revisedAngles=retake.angles", "voiceScript.actorAngles = revisedAngles",
        "try await worker.compile(script")
ordered(drawing, "func planeEvidence", "body.slots[i]==largest", "distinct(painted.colours",
        "func checkedArt(requireVolume", "high-low>=38", "DirectorDrawing.planeEvidence",
        "proof.largest*100>=total*72,proof.adjoining")

stack = ["远腿", "远臂", "躯干", "衣领", "头", "耳饰", "近腿", "近臂", "近袖口"]
layers = [(label,i,contour(path)[1]) for label in stack for i,path in enumerate(body[label])]

def bounds(rings):
    x,y = zip(*(p for ring in rings for p in ring))
    return min(x),min(y),max(x)-min(x),max(y)-min(y)

def samples(label, extra=()):
    left,top,w,h = bounds(r for name,_,r in layers if name==label)
    found = []
    for i in range(20):
        for j in range(20):
            x,y = left+(i+.5)*w/20,top+(j+.5)*h/20
            for name,index,ring in reversed(layers+list(extra)):
                if contains(ring,x,y):
                    if (name,index)==(label,0):
                        found.append((x,y))
                    break
    return found

occluder = ("头饰",0,contour("3D4052 M -21 -382 L 5 -382 L 5 -359 L -21 -359 Z")[1])
assert not samples("耳饰",[occluder])
cases = 0
for label in ("衣领","耳饰","近袖口"):
    pts = samples(label)
    assert len(pts)>=60, (label,len(pts))
    glint = label=="耳饰"
    l,t,w,h = bounds([contour(body[label][0])[1]])
    for dx,dy in ((.65,.76),(-.65,.76),(0,1)):
        if glint:
            dx,dy = -dx,-dy
        length = hypot(w*dx,h*dy)
        actual = [((x-l)/w-.5)*(w*dx/length)+((y-t)/h-.5)*(h*dy/length)+.5 for x,y in pts]
        expected = [(x-l-w/2)*dx+(y-t-h/2)*dy for x,y in pts]
        assert all(abs((a-.5)*length-b)<1e-8 for a,b in zip(actual,expected))
        fraction = .14 if glint else .30
        edge = sorted(actual)[int(len(pts)*(1-fraction))]
        share = sum(p>=edge+.008 for p in actual)/len(pts)
        assert .05<=edge<=.95 and abs(share-fraction)<.07, (label,edge,share)
        cases += 1
print(f"PASS material reference: {cases} accessory/key pairs, occluded ornament and review order")
