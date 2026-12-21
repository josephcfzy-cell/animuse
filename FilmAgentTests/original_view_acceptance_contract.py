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
        if glint:
            lower,upper=(sorted(actual)[len(pts)*n//100] for n in (78,92))
            core=[z for z in actual if lower+.008<z<upper-.008]
            assert .04<=lower<upper<=.97 and .055<=upper-lower<=.25
            assert .07<=len(core)/len(pts)<=.21
            assert sum(z>upper+.008 for z in actual)>=4
            assert sum(z<lower-.008 for z in actual)>len(pts)/2
        cases += 1
print(f"PASS material reference: {cases} accessory/key pairs, occluded ornament and review order")

# Independent paint and pen oracle on the frontal pair. Use whole contours
# for visibility and direct quadratic evaluation for edge tests.
ordered(drawing, "func verifyOriginalArtQuality(", "visibleEyeCount(head,painter:painter)==eyes.count",
        "func lidProfile(", "socket.contains(inside", "!socket.contains(outside)",
        "pen.hiddenEdges.append(index)", "func finishPortrait(", "angle != .back",
        "visibleEyePaint(slot..<(slot+1)", "let line=lidProfile(", "art.shapes[slot].ink=line",
        "try art.validateInk()", "finished.eyeGroups==head.eyeGroups", "func visibleEyeCount(",
        "visibleEyePaint(moving,in:iris,painter:painter)")
ordered(film,"!board.needsHandoff","$0.turnIntoView==true", "let portrait = !bridge && !lineless",
        "worker.finishMaterials(parts", "portrait:portrait", "worker.finishMaterials(drawing",
        "eyeCount += plate.eyes","requireOriginalCastInk(candidate")
assert "testPortraitInkFollowsTheLidWithoutChangingGazeOrSourcePaths" in runner

def lid_probes(paths, slot, mirror):
    def paint(x,y):
        return next((i for i,(_,ring) in reversed(list(enumerate(paths))) if contains(ring,x*mirror,y)),None)
    # Read the actual move/quad controls and the brow contour coordinates.
    words=front[slot].split()
    assert words[1]=="M" and words[4]=="Q"
    x0,y0,cx,cy,x1,y1=[int(words[j]) for j in (2,3,5,6,7,8)]
    brow_y=max(int(s) for s in re.findall(r"-\d{3}",front[slot+2]))
    gap=min(y0,cy,y1)-brow_y-2
    assert gap>=1.5
    _,ring=paths[slot]
    _,_,w,h=bounds([ring])
    step=min(.65,h*.09)
    for u in (.2,.5,.8):
        x=mirror*((1-u)**2*x0+2*u*(1-u)*cx+u*u*x1)
        y=(1-u)**2*y0+2*u*(1-u)*cy+u*u*y1
        if paint(x,y+step)!=slot or paint(x,y-step) not in range(slot):
            return False
    # A pressure stroke follows the vertically compressed source lid.
    # Check its maximum radius against the gap after the allowed brow fall.
    pen=min(1.25,w*.075,h*.16,gap*.32)
    assert 0 < pen/2 < gap*.30
    return True

for side in (1,-1):
    for slot in (5,8):
        assert lid_probes(front_inks,slot,side)
        assert not lid_probes(front_inks+[hidden_ink],slot,side)
        _,socket=front_inks[slot]
        _,iris=front_inks[slot+1]
        socket=[(x*side,y) for x,y in socket]
        for sign in (-1,1):
            for step in range(101):
                for x,y in iris:
                    assert contains(socket,x*side+sign*step/100,y)
print("PASS portrait reference: 4 exposed and 4 covered lids, 3,232 iris containment probes")

ordered(drawing,"func originalViewModelSheet(", "visible iris fills:", "func visibleIrisSwatches(",
        "group.pupil>0", "case .solid(let pigment)?", "visibleEyePaint(i..<(i+1)",
        "func matchesIrises(", "a.count==2,b.count==2", "if angle == .front {",
        "guard matchesIrises(visibleIrisSwatches(sourceHead,painter:model)",
        "visibleIrisSwatches(head,painter:current)")
from itertools import permutations

def iris_pairs(source,target):
    if len(source)>len(target):
        source,target=target,source
    return any(all(max(abs(x-y) for x,y in zip(a,b))<=36 for a,b in zip(source,ordered_inks))
               for ordered_inks in permutations(target,len(source)))

blue=(26,39,59)
red=(140,52,52)
assert iris_pairs([blue],[red,blue]) and iris_pairs([blue,red],[red,blue])
assert not iris_pairs([blue,blue],[red,blue]) and not iris_pairs([blue,red],[red,red])
assert iris_pairs([], [red]) and iris_pairs([blue],[])
for n in range(0,100):
    assert iris_pairs([blue,red], [red,(26,39,59+n)])==(n<=36)
print("PASS iris continuity reference: 106 colour, distinct pair, side view and missing-data cases")

# Re-evaluate the actual fixture paths in normalized raster space rather
# than assuming that a radius is measured on the longer screen dimension.
from math import cos, sin, tau

ordered(app,"guard portrait else", "DirectorDrawing.finishPortrait(", "DirectorDrawing.finishHighlights(",
        "freshLids:face.eyes", "DirectorDrawing.finishLinework(detail.parts")
ordered(drawing,"func finishHighlights(", "freshLids==groups.count","eye.eye==2,eye.pupil==1",
        "exposed(slot,centerPoint", "matching:pigment)>=8", "accents.count==groups.count",
        "lock.count==1","seen*2>=total","next.eyeGroups==head.eyeGroups")
assert "testCloseupHighlightsKeepIrisIdentityAndMovingLockAddresses" in runner
assert "case .solid(let pigment)?,.glint(let pigment,_,_,_)?" in drawing
assert "crease.towardRoot.length>=crease.length*0.82" in drawing
samples=0
for slot in (6,9):
    _,ring=front_inks[slot]
    l,t,w,h=bounds([ring])
    for cx in (.34,.5,.66):
        for gaze in (-1.,0.,1.):
            for blink in (.08,.25,.55,1.,1.2):
                # Include the translation in the moving shape and the
                # vertical blink in both the white and the iris.
                def project(x,y):
                    return x+gaze,t+(y-t)*blink
                moving=[project(x,y) for x,y in ring]
                white=[(x,t+(y-t)*blink) for x,y in front_inks[slot-1][1]]
                for i in range(128):
                    a=i*tau/128
                    spot=project(l+cx*w+.155*w*cos(a),t+.33*h+.155*h*sin(a))
                    assert contains(moving,*spot) and contains(white,*spot)
                    samples+=1
                pigment=0
                for row in range(6):
                    for col in range(6):
                        u,v=(col+.5)/6,(row+.5)/6
                        if hypot(u-cx,v-.33)>.155 and contains(moving,*project(l+w*u,t+h*v)):
                            pigment+=1
                assert pigment>=8
print(f"PASS iris glint reference: {samples} moving and blinking contour probes")

strand=contour(re.search(r'let strand="([^"]+)"',art).group(1))[1]
l,t,w,h=bounds([strand])
def lock_exposure(cover):
    seen=total=bright=before=after=0
    for i in range(16):
        for j in range(24):
            u,v=(i+.5)/16,(j+.5)/24
            x,y=l+w*u,t+h*v
            if not contains(strand,x,y):
                continue
            total+=1
            if cover and contains(cover,x,y):
                continue
            seen+=1
            bright+=abs(v-.36)<.057
            before+=v<.287
            after+=v>.433
    return seen>=48 and seen*2>=total and 6<=bright<=seen/4 and before>=8 and after>=12
assert lock_exposure(None)
assert not lock_exposure([(-9,-455),(9,-455),(9,-403),(-9,-403)])
assert not lock_exposure([(-9,-437),(9,-437),(9,-427),(-9,-427)])
ordered(drawing,"func finishHighlights(", "let ribbons=slots.dropFirst()", "strip.ring.allSatisfy",
        "ribbons.count==1","let peak=lock.root.lerp(lock.tip,target)", "inside==total", "bands+=1")
ordered(drawing,"func strongestFold(","a.substrate==b.substrate", "a.exit.dot(b.entrance)",
        "end.command==last ? 1", "depths.allSatisfy", "func bodyPen(",
        "strongestFold(folds,last:last)", "start=pressure(distance)", "distance+=edge.length",
        "end=pressure(distance)")
ordered(drawing,"let inset=glint","(upper+0.008,swatch)","result[i]=part.withArt(art)")
for test in ("testLayeredHairUsesOnlyTheExposedInsetAndKeepsMotionSlots",
             "testSplitFoldCarriesOneTaperAcrossTheClosingCommand"):
    assert "func "+test+"() throws" in art and test in runner

# The highlight is authored on its own tapered path inside the lock.
# Its local centre must project back to the same root-to-tip landmark.
hair_test=section(art,"func testLayeredHairUsesOnlyTheExposedInsetAndKeepsMotionSlots()", "func testLocalLight")
inset=contour(re.search(r'let ribbon="([^"]+)"',hair_test).group(1))[1]
cover=contour(re.search(r'let mask=DirectorPart\([^\n]*,"([^"]+)"',hair_test).group(1))[1]
count=0
for sign in (-1,1):
    for slant in (-.35,0,.24):
        def shear(x,y):
            return sign*(x+(y+449)*slant),y
        ribbon=[shear(*p) for p in inset]
        lock=[shear(*p) for p in strand]
        mask=[shear(*p) for p in cover]
        assert all(contains(lock,*p) for p in ribbon)
        left,top,width,height=bounds([ribbon])
        rx,ry=shear(0,-449)
        tx,ty=shear(0,-405)
        dx,dy=tx-rx,ty-ry
        dx,dy=dx/hypot(dx,dy),dy/hypot(dx,dy)
        length=hypot(width*dx,height*dy)
        def axis(x,y):
            return .5+(((x-left)/width-.5)*width*dx+((y-top)/height-.5)*height*dy)/length
        for key in (-1,0,1):
            target=.36+.09*key*dx
            peak=axis(rx+target*(tx-rx),ry+target*(ty-ry))
            full=covered=before=after=0
            for col in range(32):
                for row in range(48):
                    x,y=left+width*(col+.5)/32,top+height*(row+.5)/48
                    if not contains(ribbon,x,y):
                        continue
                    assert contains(lock,x,y)
                    depth=axis(x,y)-peak
                    physical=((x-rx)*dx+(y-ry)*dy-target*hypot(tx-rx,ty-ry))/length
                    assert abs(depth-physical)<1e-10
                    before+=depth<-.093
                    after+=depth>.093
                    if abs(depth)<.077:
                        full+=1
                        covered+=contains(mask,x,y)
            assert min(full,before,after)>10 and covered/full>.90
            count+=1
print(f"PASS layered hair reference: {count} shear, reflection and light combinations with an occluder")

# Resolve the actual split path geometrically. The left-hand taper crosses
# the closing command in either direction. Rotate the first command too.
fold_test=section(art,"func testSplitFoldCarriesOneTaperAcrossTheClosingCommand()", "func testOriginalArmGap")
count=0
for name in ("split","reverse"):
    ring=contour(re.search('let '+name+'="([^"]+)"',fold_test).group(1))[1]
    for offset in range(len(ring)):
        points=ring[offset:]+ring[:offset]
        for sign in (1,-1):
            run=sorted([(sign*x,y) for x,y in points if x<=-39],key=lambda p:p[1])
            distances=[hypot(y-v,x-u) for (x,y),(u,v) in zip(run,run[1:])]
            assert max(distances)<14<sum(distances)
            widths=[1-.88*sum(distances[:i])/sum(distances) for i in range(len(run))]
            assert all(abs(a-b)<1e-8 for a,b in zip(widths,[1,.78,.56,.34,.12]))
            indices=[points.index((sign*x,y)) for x,y in run]
            assert len({(b-a)%len(points) for a,b in zip(indices,indices[1:])})==1
            remaining=[d for d,((x,y),(u,v)) in zip(distances,zip(run,run[1:])) if v<-275 or y>-263]
            assert len(remaining)==2 and all(d<14 for d in remaining)
            count+=1
print(f"PASS split fold reference: {count} winding, starting vertex and mirror variants")
# A dark fold must point back towards its wide root, including after
# mirroring and reversing the source command stream.
for sign in (1,-1):
    for reverse in (True,False):
        root=(sign*-42,-289)
        tip=(sign*-39,-252)
        a,b=(tip,root) if reverse else (root,tip)
        def width(p):
            return 6*(-252-p[1])/37
        direction=1 if width(a)<width(b) else -1
        dx,dy=direction*(b[0]-a[0])*6,direction*(b[1]-a[1])*37
        def depth(p):
            return .5+((p[0]+39*sign)/6*dx+(p[1]+270.5)/37*dy)/hypot(dx,dy)
        assert depth(root)>.698 and depth(tip)<.682
print("PASS strand and fold reference: visible, fully hidden and locally occluded shine, four fold orientations")

# Keep the reference tied to the actual repair path, even for actors
# without a second angle. Test geometry separately from source wiring.
ordered(service, "func redrawOriginalActor(", "description += try DirectorDrawing.originalViewModelSheet(parts)",
        "func validateParts(", "requireOriginalArtQuality(parts)",
        "requireOriginalRetake(parts,against:priorDrawing,addingSpeech:addingSpeech)",
        "try repaired.validateAngle(")
ordered(drawing, "func requireOpenHand(", "try connectedPalm(", "guard separated else")
ordered(drawing, "func requireOriginalRetake(", "try checkBones(", "try checkEyes(",
        "try checkCostume(", "func requireOriginalViewIdentity(", "try checkBones(",
        "try checkCostume(", "try checkEyes(")
for name in ("testRetakeProtectsPaintedEyeSpacingIrisSidesAndCostumeOrder",
             "testOriginalHingeSplitSurvivesSmallCorrectionsAndRejectsDrift"):
    assert "func "+name+"() throws" in art and name in section(runner,"EXTRA = PRODUCTION","\ndef ")

pieces=json.loads(re.search(r'static let character = #"""(.*?)"""#',art,re.S).group(1))["pieces"]
arm=next(piece for piece in pieces if piece["part"]=="近臂")
shoulder=arm["x"],arm["y"]
elbow,wrist=arm["limb"][:2],arm["limb"][2:4]
def split_at(joint,scale):
    def length(a,b):
        return hypot(scale*(a[0]-b[0]),abs(scale)*(a[1]-b[1]))
    upper,lower=length(shoulder,joint),length(joint,wrist)
    return upper/(upper+lower)

head_width=bounds(r for _,r in front_inks)[2]
for scale in (-1.8,-1,0.75,1,2):
    reference=split_at(elbow,1)
    for joint,ok in (((elbow[0]+1,elbow[1]-2),True),((shoulder[0]+12,shoulder[1]+41),False)):
        assert abs(joint[1]-elbow[1])<40
        for limit in (.10,.16):
            assert (abs(split_at(joint,scale)-reference)<=limit)==ok
    for shift,ok in ((1,True),(9,False)):
        def eye_gap(dx):
            xs=sorted(scale*(x+offset) for (x,_),offset in zip(front_eyes,(dx,-dx)))
            return (xs[1]-xs[0])/(abs(scale)*head_width)
        assert (abs(eye_gap(shift)-eye_gap(0))<=.075)==ok

# Same pigment counts can describe opposite trim designs.
def trim(rows):
    paths=[contour(f"{ink} M 37 {y} L 75 {y} L 75 {y+10} L 37 {y+10} Z")
           for y,ink in zip((-205,-195),rows)]
    return [visible(paths,x+.5,y+.5) for y in range(-205,-185) for x in range(37,75)]
stripe=trim(("60483B","CC9E66"))
flipped=trim(("CC9E66","60483B"))
assert Counter(stripe)==Counter(flipped)
def separation(samples):
    def level(ink):
        return sum(i//38+.5 for i,p in enumerate(samples) if p==ink)/samples.count(ink)/20
    return level("60483B")-level("CC9E66")
assert separation(stripe)<-.24 and separation(flipped)>.24

# Independent unit-grid flood fill, with the digits excluded from palm
# support. Every landmark is painted even in the disconnected example.
for sign in (1,-1):
    bases=[sign*x for x in (-12,-6,0,6,12)]
    for top,ok in ((-135,True),(-120,False)):
        paint={(x,y) for x in range(-15,16) for y in range(-140,-103) if y<=-126 or y>=top}
        sites={(0,-130),(0,-108)} | {(x,-108) for x in bases}
        assert sites<=paint
        reached={(0,-130)}
        todo=list(reached)
        while todo:
            x,y=todo.pop()
            for p in ((x-1,y),(x+1,y),(x,y-1),(x,y+1)):
                if p in paint and p not in reached:
                    reached.add(p)
                    todo.append(p)
        assert (sites<=reached)==ok
    for web in (False,True):
        for a,b in zip(bases[1:],bases[2:]):
            gap=[(a+b)/2+d for d in (-.5,0,.5)]
            assert all(min(abs(x-base) for base in bases)>2 and
                       not (web and -10<=x*sign<=15) for x in gap)==(not web)
print("PASS retake reference: five signed scales, eye spacing, elbow split, reversed trim and mirrored palm defects")

# Independently rasterise the two authored faces at double the fitter's
# resolution. Check actual colour exposure with and without an occluder.
ordered(app,"guard portrait else","DirectorDrawing.finishFaceVolume(base.parts",
        "DirectorDrawing.finishPortrait(volume.parts","freshLids:face.eyes","detail.bands,volume.planes")
ordered(film,"planes += plate.planes","requireOriginalCastInk(candidate","if planes>0")
ordered(drawing,"func finishFaceVolume(","angle != .back,look.key != .diffuse",
        "visibleEyeCount(head,painter:painter)==eyes.count","candidates.count==1",
        "case .solid(_)? = surface.field","distances[y*side+x]","guard r>=clearance",
        "guard longest>=4","radius:edge/0.888","try torsoOrHeadProof(next")
assert "testFaceVolumeFollowsKeyLightAndPreservesEyeAndJawRegistration" in runner

def jaw_samples(paths,slots):
    left,top,w,h=bounds([paths[0][1]])
    boxes=[bounds([paths[i][1]]) for i in slots]
    corners=[((x+a*dx-left)/w,(y+b*dy-top)/h) for x,y,dx,dy in boxes
             for a in (0,1) for b in (0,1)]
    u=sum(x for x,y in corners)/len(corners)
    v=sum(y for x,y in corners)/len(corners)
    grid=[((i+.5)/64,(j+.5)/64) for i in range(64) for j in range(64)]
    support=[(x,y) for x,y in grid if visible(paths,left+w*x,top+h*y)==paths[0][0]]
    return u,v,corners,support

occlusion=contour("273B53 M -62 -393 L 65 -393 L 65 -325 L -62 -325 Z")
jaw_cases=0
for paths,slots,edges in [(front_inks,[5,8],[.58,.54,.54]),(list(map(contour,body["头"])),[5],[.46,.42,.42])]:
    u,v,corners,support=jaw_samples(paths,slots)
    assert len(support)>384
    for sign,edge in zip((-1,0,1),edges):
        cx=.5+(u-.5)*.35+sign*.105
        cy=v-.065
        radius=edge/.888
        assert max(hypot(x-cx,y-cy) for x,y in corners)<radius*.88
        for flip in (False,True):
            # Evaluate the actual two gradient stops on either side of the arc.
            center=1-cx if flip else cx
            def fraction(x,y):
                return hypot((1-x if flip else x)-center,y-cy)/radius
            shaded={(x,y) for x,y in support if fraction(x,y)>=.896}
            light={(x,y) for x,y in support if fraction(x,y)<=.88}
            assert .15*len(support)<len(shaded)<.35*len(support)
            assert len(light)>.60*len(support)
            assert sum(y>v+.12 for _,y in shaded)>.75*len(shaded)
            if flip:
                assert (shaded,light)==before_mirror
            else:
                before_mirror=(shaded,light)
            jaw_cases+=1
_,eye_y,_,covered=jaw_samples(front_inks+[occlusion],[5,8])
assert not any(y>eye_y+.12 for _,y in covered)
assert all(visible(front_inks+[occlusion],*p)=="1A273B" for p in front_eyes)
print(f"PASS face volume reference: {jaw_cases} view, light and reflection combinations plus covered jaw with visible eyes")

# Paint follows the final posed geometry, including live collision corrections.
# The source, eye glints, masks and project paint keys must not be rewritten.
runtime=(ROOT/"Animuse/Core/VectorPointAnimation.swift").read_text()
model=(ROOT/"Animuse/Core/Project.swift").read_text()
ordered(runtime,"LiveCloth.evaluate(layer:layer,authored:keyed","posed = sample.replacingPositions(",
        "func renderedSlots(layer: Layer","layer.hasPointKeys","pose.switchDrawings[layer.id]==nil",
        "surface=posed.shadingMotion(", "surface.drawingSlots(")
ordered(runtime,"func shadingMotion(", "source.gradient==current.gradient","current.paintStyle==nil",
        "result.shapes[i].gradient=ramp","private struct Fit","let area=xx*yy-xy*xy",
        "let transported=fit.normal(normal)","let world=stage.applyVector(moved)",
        "case .strand:", "case .crease:", "case .cloth,.backHair:", "PaintStyle.check(result)")
for kind in ("strand","crease","cloth","backHair"):
    assert f".motionShade=motionShade(.{kind},look)" in drawing
assert "if oldValue != gradient { motionShade=nil }" in model
assert "testMotionShadeTracksSkirtCompressionWithoutTouchingUserPaint" in runner

# Solve the material-plane equation independently. Project three transported
# contour landmarks to a plane, then recover the original gradient index at
# every other point on the actual authored paths. Translation must cancel.
def normalized(x,y):
    d=hypot(x,y)
    return x/d,y/d

def transport_case(ring,axis,matrix,translation):
    x,y,w,h=bounds([ring])
    def tone(p):
        return .5+axis[0]*((p[0]-x)/w-.5)+axis[1]*((p[1]-y)/h-.5)
    a,b,c,d=matrix
    mapped=[(a*u+b*v+translation[0],c*u+d*v+translation[1]) for u,v in ring]
    left,top,width,height=bounds([mapped])
    (x0,y0),(x1,y1),(x2,y2)=mapped[:3]
    z0,z1,z2=map(tone,ring[:3])
    det=(x1-x0)*(y2-y0)-(y1-y0)*(x2-x0)
    nx=((z1-z0)*(y2-y0)-(z2-z0)*(y1-y0))/det
    ny=((x1-x0)*(z2-z0)-(x2-x0)*(z1-z0))/det
    assert abs(a*nx+c*ny-axis[0]/w)<1e-9
    assert abs(b*nx+d*ny-axis[1]/h)<1e-9
    for p,(u,v) in zip(ring,mapped):
        assert abs(tone(p)-(z0+nx*(u-x0)+ny*(v-y0)))<1e-9
    center=z0+nx*(left+width/2-x0)+ny*(top+height/2-y0)
    return center,hypot(nx*width,ny*height)

pleat=contour("485E78 M -42 -215 L -34 -215 L -38 -155 Z")[1]
panel=contour("708CA8 M -54 -232 L 15 -232 L 15 -132 L -54 -132 Z")[1]
cases=0
for ring,axis,stops in [(strand,(0,1),(.287,.303,.417,.433)),(inset,(0,1),(.289,.305,.459,.475)),
                        (pleat,(0,-1),(.682,.698)),(panel,normalized(69*.65,100*.76),(.692,.708))]:
    for angle in (-.34,-.17,0,.17,.34):
        for shear in (-.2,-.05,0,.05,.2):
            for stretch in (.80,1,1.20):
                u,v=cos(angle),sin(angle)
                matrix=(u,u*shear-v*stretch,v,v*shear+u*stretch)
                center,size=transport_case(ring,axis,matrix,(0,0))
                alt=transport_case(ring,axis,matrix,(317,-135))
                assert max(abs(center-alt[0]),abs(size-alt[1]))<1e-9
                for bias in (-.065,0,.065):
                    mid=(stops[0]+stops[-1])/2
                    delta=.5+(mid-center)/size-mid+bias
                    move=min(.12,.996-stops[-1],max(-.12,.004-stops[0],delta))
                    out=[s+move for s in stops]
                    assert 0<out[0]<out[-1]<1
                    assert all(abs((b-a)-(d-c))<1e-10 for a,b,c,d in zip(stops,stops[1:],out,out[1:]))
                    if angle==shear==bias==0 and stretch==1:
                        assert abs(move)<1e-10
                    cases+=1
print(f"PASS motion paint reference: {cases} rotation, shear, compression and band cases, invariant to translation")
