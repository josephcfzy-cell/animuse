"""Source wiring + independent low-resolution stage art oracle. No Swift/API."""
from collections import Counter
from pathlib import Path

root = Path(__file__).resolve().parents[1]
art = (root/"Animuse/App/DirectorArt.swift").read_text()
stage = (root/"Animuse/App/DirectorStage.swift").read_text()
app = (root/"Animuse/App/AppModel+FilmAgent.swift").read_text()
service = (root/"Animuse/App/ProductionAgent.swift").read_text()

def ordered(source,*needles):
    cursor=0
    for token in needles:
        at=source.find(token,cursor)
        assert at>=0,token
        cursor=at+len(token)

ordered(art,"struct DirectorScenery: Codable", "case far, mid, near", "var landmark:String? = nil",
        "let local = places.flatMap", "board.sharedAssetDirection", "settled.depth = piece.depth",
        "landmark:landmark", 'layer.tags.append("film-design-depth:"', 'layer.tags.append("film-design-landmark")')
ordered(art,"func productionEvidence(marks:", "let native=try layers(", "HTMExport.flatten(shape.commands)",
        "return winding != 0", "guard !holes.contains", "func measureProduction(", "native.sorted",
        "layer.maskStencils.compactMap", "layer.anim.opacity.value(at:0)", "hits.removeAll",
        "hits[j].weight *= q", "hit.weight>=0.20 && hit.delta>=0.045", "iconContours.insert",
        "far>=24,mid>=24,near>=8", "iconSwatches.count>=2,shadedSamples>=12",
        "let mark=Double(x)*19.2", "人物站位", "foreground && $0.weight>=0.28")
ordered(app, "var rebuiltProductionSet=false", "let productionMarks=board.originalLook==nil", "if let accepted=lockedSets[name]",
        'guard board.originalLook==nil else', "if let existing = originalSets[name]",
        "existing.productionEvidence", "originalSets[name]=nil", "rebuiltProductionSet=true",
        "progress?.visualPassed=false", "DirectorScenery.instructions+depth+design",
        "places:places,marks:marks ?? []", "try $0.productionEvidence(marks:marks", "script.shotRepair = !rebuiltProductionSet",
        "let cachedVisualApproved = !rebuiltProductionSet")
ordered(service, "func repairVisualAssets(", "guard setNames.isDisjoint(with:lockedSets)", "let marksBySet=board.originalLook==nil",
        "DirectorScenery.instructions+correction+depth+design", "places:locations,marks:marks ?? []",
        "try $0.productionEvidence(marks:marks", "revisedSets[name] = revised")
ordered(stage, "static func stageLocations(", "drawing.measureProduction(scene.layers", 'layer.tags.append("film-set:"+name)',
        "var layersAtDepth=", "case .far: draft.layers[k].planeDistance = 17-offset",
        "case .mid: draft.layers[k].planeDistance = 14-offset", "case .near: draft.layers[k].planeDistance = 11.5-offset",
        'contains("film-design-depth:far")', "let stageMarks:[String:[Int]]?", "productionMarks:stageMarks")

# An original abstract stage test, not a bundled animation template or a
# Swift renderer. Independent painter order and piece alpha use reference
# rectangles and a polygon point-in-fill, then count at identical grid positions.
def poly_contains(points,p):
    crossings=0
    for (ax,ay),(bx,by) in zip(points,points[1:]+points[:1]):
        if (ay>p[1]) != (by>p[1]):
            crossings += p[0] < ax + (p[1]-ay) * (bx-ax) / (by-ay)
    return crossings % 2 == 1

def rect(x,y,w,h):
    return [(x,y),(x+w,y),(x+w,y+h),(x,y+h)]

def shape(x,y,w,h,color,gradient=False):
    return rect(x,y,w,h),color,gradient

def paint(layers,p):
    under=.10
    visible=[]
    for i,(role,alpha,front,paths,holes) in enumerate(layers):
        if any(poly_contains(h,p) for h in holes): continue
        index=next((i for i in reversed(range(len(paths))) if poly_contains(paths[i][0],p)),None)
        if index is None: continue
        _,color,gradient=paths[index]
        visible=[(r,c,w*(1-alpha),d*(1-alpha),g,s) for r,c,w,d,g,s in visible if alpha < 1]
        visible.append((i,index,alpha,abs(color-under)*alpha,gradient,color))
        under=under*(1-alpha)+color*alpha
    return visible

def result(layers,mark=50):
    hist=Counter()
    icon=Counter()
    swatches=set()
    grad=0
    for y in range(30,1080,60):
        for x in range(40,1920,80):
            strokes=[h for h in paint(layers,(x,y)) if h[2]>=.20 and h[3]>=.045]
            hist.update(set(layers[h[0]][0] for h in strokes))
            for row,col,_,_,g,s in strokes:
                if layers[row][0]=="mid":
                    icon[col]+=1
                    swatches.add(s)
            grad+=any(h[4] for h in strokes)
    grounded=any(any(layers[h[0]][0]!="far" and not layers[h[0]][2] and h[2]>=.20 and h[3]>=.045
                     for h in paint(layers,(mark*19.2,y))) for y in (846,876,906))
    body_clear=not any(layers[h[0]][2] and h[2]>=.28
                       for dx in (-42,0,42) for y in (310,430,550,670,790)
                       for h in paint(layers,(mark*19.2+dx,y)))
    good=hist["far"]>=24 and hist["mid"]>=24 and hist["near"]>=8 and 12<=sum(icon.values())<=180 and len(icon)>=3
    return good and len(swatches)>=2 and grad>=12 and grounded and body_clear, (dict(hist),sum(icon.values()),grounded,body_clear)

far=("far",1,False,[shape(0,0,1920,715,.24,True)],[])
mid=("mid",1,False,[shape(470,280,840,350,.61),shape(730,480,380,165,.43),shape(0,800,1920,280,.33)],[])
near=("near",1,True,[shape(1400,915,520,165,.82)],[])
baseline=(far,mid,near)
assert result(baseline)[0],result(baseline)
assert not result((far,("mid",1,False, [shape(0,0,1920,1080,.46),*mid[3]],[]),near))[0] # occluded far
assert not result((far,mid,("near",1,True,[shape(1400,915,520,165,.82)],[rect(1399,914,522,169)])))[0] # near removed by aperture
assert not result((far,mid,("near",1,True,[shape(1400,915,520,165,.82),shape(938,420,46,245,.82)],[])))[0] # crop enters performer lane
assert not result((far,("mid",1,False,[*mid[3][:-1],shape(0,930,1920,150,.33)],[]),near))[0] # floating floor
assert not result((("far",1,False,[shape(0,0,1920,715,.24)],[]),mid,near))[0] # absent light gradients
assert not result((far,("mid",1,False,[shape(450,280,800,360,.48),shape(450,280,800,360,.48),shape(0,800,1920,280,.33)],[]),near))[0] # identical hidden geometry
assert not result((far,mid,("near",.10,False,near[3],[])))[0] # near is only nominal
print("PASS source + 8 independent native-art sampling models (one positive, seven invalid); no Swift, Metal or provider")
