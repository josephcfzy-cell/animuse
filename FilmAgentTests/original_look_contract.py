"""Independent look/visible paint reference + source entry guards; no Apple/model run."""
from pathlib import Path
import random
import re

root = Path(__file__).resolve().parents[1]
def file(p):
    return (root / p).read_text()
def order(text, *needles):
    for n in needles:
        _, sep, text = text.partition(n)
        assert sep, n

board = file("Animuse/App/ProductionAgent.swift")
film = file("Animuse/App/AppModel+FilmAgent.swift")
story = file("Animuse/App/FilmAgentStory.swift")
art = file("Animuse/App/DirectorArt.swift")
ui = file("Animuse/UI/ChatView.swift")
order(story, 'static let originalArtMarker = "【原画精制】"', 'static func productionControls',
      'if last == originalArtMarker', 'return (lines.joined', 'static func addingProductionControl')
order(ui, 'ChatStoryAction.movie(vm.chatDraft', 'addingProductionControl(FilmAgentStory.originalArtMarker',
      'Label("原画精制 · 从零绘制"', '.disabled(!canSubmit || !attachments.isEmpty')
order(film, 'let controls = FilmAgentStory.productionControls(visualConsent.story)', 'if controls.originalArt',
      'guard !isEpisode, !reuseCast, assets.source == nil', 'if visualConsent.enabled',
      'if controls.originalArt { instruction +=', 'try board.requireOriginalLook(active:controls.originalArt)',
      'if let saved {\n                    board = saved.board', 'let candidate = try await client.reviewedBoard',
      '原画美术设定已锁定', 'DirectorScenery.', 'DirectorPropDrawing.input', 'board.sharedAssetDirection')
assert 'let pixelReview=visualConsent.enabled && !reusedAssembledArt' in film
assert 'originalLook = try box.decodeIfPresent(OriginalLook.self' in board
order(board, 'func checkRevision(', 'guard revised.originalLook == original.originalLook', 'guard localizedOnly')
order(art, 'func checkedArt(requireVolume', 'let drawing=try art()', 'guard requireVolume else',
      'for shape in drawing.shapes', 'hits.sort', 'if winding != 0 { pixels', 'high-low>=38')
order(film, 'func requireOriginalCastInk(_ sources:[DirectorStage.Source],',
      'try DirectorDrawing.requireOriginalArtQuality(parts)', 'try requireOriginalCastInk(script.sources,angles:script.actorAngles)',
      'drawing.checkedArt(requireVolume:true)', 'script.board = board', 'let miMoLines')
order(film, 'try requireOriginalCastInk(revisedSources,angles:revisedAngles)', 'script.sources = revisedSources', 'try await worker.compile(script')
order(board, 'for name in propNames.sorted()', 'DirectorPropDrawing.originalArtInstructions',
      'try $0.checkedArt(requireVolume:board.originalLook != nil)')

flag = "【原画精制】"
visual = "【云端视觉审片】"
def mode(raw):
    lines=raw.strip().splitlines()
    has_visual=len(lines)>1 and lines[-1].strip()==visual
    if has_visual: lines.pop()
    markers=set()
    while lines and lines[-1].strip() in {flag,"【沿用本任务角色】","【锁定原文分镜】"}:
        markers.add(lines.pop().strip())
    return flag in markers,has_visual,"\n".join(lines)
for sep in ["\n","\r\n"]:
    sample="剧情成片：她在站台举灯。"
    assert mode(sample+sep+flag)==(True,False,sample)
    assert mode(sample+sep+flag+sep+visual)==(True,True,sample)
    assert mode(sample+sep+"「"+flag+"」")== (False,False,sample+"\n「"+flag+"」")
    assert mode(sample+sep+flag+sep+"车灯熄灭。")[0] is False

luma=lambda a: sum(i*j for i,j in zip(a,(2126,7152,722)))
def valid(colors):
    if len(colors)!=5 or any(not re.fullmatch(r"#[0-9a-fA-F]{6}",x) for x in colors):
        return False
    rgb=[tuple(int(x[i:i+2],16) for i in (1,3,5)) for x in colors]
    if len(set(rgb))!=5: return False
    a,b,c=map(luma,rgb[:3])
    return min(b-a,c-b)>=357_000 and c-a>=1_020_000 and sum(abs(x-y) for x,y in zip(*rgb[3:]))>=90
ok=["#172133","#526D7B","#D9C59F","#D8663A","#708CAA"]
assert valid(ok)
assert not valid(ok[:2]+["#677280"]+ok[3:])
assert not valid(ok[:3]+["#708BAA","#708CAA"])
assert not valid([ok[2],ok[1],ok[0],*ok[3:]])
rng=random.Random(671)
for _ in range(2000):
    a=rng.randrange(0,60); b=rng.randrange(81,150); c=rng.randrange(181,256)
    colors=["#"+f"{v:02x}"*3 for v in (a,b,c)]+ok[3:]
    assert valid(colors)==(min(b-a,c-b)>=36 and c-a>=102)

# Rectangles tested as exact 24x24 painted regions against the visible tonal
# quantiles; hiding a contrast layer or adding tiny dots cannot buy a pass.
def tone_pass(rects):
    cells=[]
    for y in range(24):
        for x in range(24):
            tone=next((k for x0,y0,x1,y1,k in reversed(rects) if x0<=x<x1 and y0<=y<y1),None)
            if tone is not None: cells.append(tone)
    cells.sort()
    n=max(10,(len(cells)+9)//10)
    return len(cells)>=64 and cells[-n]-cells[n-1]>=38
for start in range(4):
    for width in range(1,20):
        base=(0,0,24,24,50)
        lit=(start,0,start+width,24,145)
        assert tone_pass([base,lit])==(width*24>=58 and (24-width)*24>=58)
        assert not tone_pass([lit,base])
        assert not tone_pass([base,(start,0,start+width,24,70)])
assert not tone_pass([(2,2,5,5,50),(2,2,4,4,210)])
print("PASS source: one explicit fresh art lane, no implicit image consent; 2,000 palette and 229 visible-paint reference cases; no Swift/API.")

# Independent (x,y) components for the physical subject and its facets.
# Each negative below passed the previous histogram-only check.
def modelled(rects):
    ink = {(x,y):c for x0,y0,x1,y1,c in rects for x in range(x0,x1) for y in range(y0,y1)}
    def neighbors(p):
        x,y=p
        return {(x-1,y),(x+1,y),(x,y+1),(x,y-1)}
    def components(points):
        left=set(points)
        while left:
            group={left.pop()}
            frontier=group.copy()
            while frontier:
                more=neighbors(frontier.pop()) & left
                left-=more
                frontier|=more
                group|=more
            yield group
    body=max(components(ink),key=len)
    if len(body)<.72*len(ink):
        return False
    planes=[(value,group) for value in set(ink.values())
            for group in components(p for p in body if ink[p]==value)
            if len(group)>=max(8,.08*len(ink))]
    return any(abs(c-d)>=38 and sum(len(neighbors(p)&b) for p in a)>=4
               for c,a in planes for d,b in planes)

for gap in range(1,6):
    for cut in range(5,15):
        separate=[(0,0,cut,24,32),(cut+gap,0,24,24,203)]
        assert tone_pass(separate) and not modelled(separate)
        joined=[(0,0,cut,24,32),(cut,0,24,24,203)]
        assert tone_pass(joined) and modelled(joined)
for false_volume in ([(x,0,x+1,24,32 if x%2 else 203) for x in range(24)],
                     [(0,0,17,24,105),(18,0,21,24,32),(21,0,24,24,203)],
                     [(0,0,12,12,32),(12,11,24,23,203)]):
    assert tone_pass(false_volume) and not modelled(false_volume)
print("PASS prop reference: 50 joined, 50 separated, stripes, remote pair and single-edge contact")
