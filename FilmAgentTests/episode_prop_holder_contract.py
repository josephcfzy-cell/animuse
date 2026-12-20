#!/usr/bin/env python3
"""Source links and independent reference cases, not Swift or pixel execution."""
import itertools
import math
import re
from pathlib import Path

repo = Path(__file__).resolve().parents[1]
story = (repo / "Animuse/App/FilmAgentStory.swift").read_text()
core = story.split("enum FilmSeriesContinuity", 1)[1]
stage = (repo / "Animuse/App/DirectorStage.swift").read_text()
for token in (
    "struct LinkedHolder: Codable, Hashable, Sendable",
    "struct LinkedPropWitness: Codable, Hashable, Sendable",
    "a.utf8.elementsEqual(b.utf8)", "FilmAgentStory.routingBrief(brief)",
    "original.count==beats.count", "beats.count==board.shots.count", "result.isEmpty",
    "linkedEqual(board.cast[first].name,prior.name)", "$0[first] == prior.id",
    "exact[i] == LinkedExchange(giver:giver,receiver:receiver)",
    "try board.propHolders()", "expected==nil || item.id==expected",
    "try DirectorStage.handoffNotes(board,seconds:seconds,in:p)",
    "for frame in cuts[i] where frame != firstFrame && frame != lastFrame",
    "Pose.unprojected(project:sample,time:time)",
    "FilmPerformanceAudit.point(.init(bone:palm.bone,layer:palm.layer),in:pose)",
    "hand.distance(to:matrix.apply(prop.pivot)) < 1e-4", "pose.isVisible(prop)",
    "let cuts=source.cuts(in:p)", "first==witness.firstPalm,last==witness.lastPalm",
):
    assert token in core, token
for token in (
    'root.tags.contains("director:drawn-rig")', 'bones[2].tags.contains("director:hand")',
    'bones[2].parentID == bones[1].id', 'return try transferPalm(actor,name:board.cast[actor].name',
):
    assert token in stage, token


def canonical_beats(prose):
    prose = re.sub(r"[,，]\s*(?=然后|接着|随后|最后|紧接着)", "。", prose)
    prose = re.sub(r"(?<=[走跑步手])(?=然后|接着|随后|紧接着)", "。", prose)
    beats = [s.strip() for s in re.split("[。！？!?；;\r\n]", prose) if s.strip()]
    return [None, beats[0], None] if len(beats) == 1 else beats + [None] if len(beats) == 2 else beats


# Run the actual raw pattern in a separate regex implementation. It should
# preserve the separator grid without promoting a quote to an instruction.
pattern = re.compile(core.split('let quotes = #"', 1)[1].split('"#', 1)[0])
key = "星星"
names = ("林舟", "阿宁", "简遥")


def facts(text, n=3):
    stripped = pattern.sub(lambda m: re.sub("把"+key+"(?:当面)?递给", lambda hit: "·"*len(hit[0]), m[0]), text)
    a, b = canonical_beats(text), canonical_beats(stripped)
    found = {}
    for shot, beat in enumerate(b):
        for clause in re.split("[,，]", beat or ""):
            hit = re.search("把"+key+"(?:当面)?递给", clause.strip())
            if hit:
                clause = clause.strip()
                pair = clause[:hit.start()], clause[hit.end():]
                if len(a) != n or len(b) != n or found or not all(r in names for r in pair) or pair[0] == pair[1]:
                    raise ValueError(clause)
                found[shot] = pair
    return found


def fail(fun):
    try:
        fun()
    except ValueError:
        return
    raise AssertionError("refused candidate passed")


examples = 0
for a, b in itertools.permutations(names, 2):
    for done in ("递给", "当面递给"):
        for pair in ("“”", "「」", "『』", "‘’", '""', "''", "《》", "«»", "‹›", "【】", "（）", "()", "\x60\x60"):
            clause = f"{a}把{key}{done}{b}"
            assert facts(f"窗外雨停。交接，{clause}。天黑。") == {1: (a, b)}
            assert facts(f"窗外雨停。字幕{pair[0]}{clause}{pair[1]}。天黑。") == {}
            assert facts(f"窗外雨停。字幕{pair[0]}{clause}") == {}
            fail(lambda: facts(f"窗外雨停。{a}没有把{key}{done}{b}。天黑。"))
            fail(lambda: facts(f"窗外雨停。{clause}，{b}把{key}{done}{a}。天黑。"))
            examples += 5
assert facts(f"林舟把{key}递给阿宁。") == {1: ("林舟", "阿宁")}
assert facts(f"新雨。林舟把{key}递给阿宁。") == {1: ("林舟", "阿宁")}
# “然后” inside a quote counts in the legacy visual alignment, but
# neither its fake give nor its punctuation can relocate the real give.
quoted = f"雨夜。镜外「林舟把{key}递给阿宁，然后回头」；林舟把{key}当面递给阿宁。收尾。"
grid = canonical_beats(quoted)
assert facts(quoted,n=len(grid)) == {len(grid)-2: ("林舟", "阿宁")}
fail(lambda: facts(quoted,n=len(grid)-1))


def plan(order, approved, cues, required):
    ids = {person: i+27 for i, person in enumerate(names)}
    cast = tuple((name, ids[name]) for name in order)
    actual, owner, transfers = [], None, {}
    for shot, (prop, mode, giver, rec) in enumerate(cues):
        if prop == key:
            if giver is None and owner is None:
                raise ValueError("decorative first")
            if mode == "give":
                if giver is None or rec is None or giver == rec or transfers:
                    raise ValueError("not a single direct give")
                transfers[shot] = (cast[giver][0], cast[rec][0])
            elif mode != "carry":
                raise ValueError("unsupported transition")
            if giver is not None:
                if owner is not None and owner != giver:
                    raise ValueError("unwitnessed change")
                owner = rec if rec is not None else giver
            if not actual and cast[owner] != approved:
                raise ValueError("wrong historical identity")
        if owner is not None:
            actual.append(cast[owner])
    if not actual or transfers != required:
        raise ValueError("false action claim")
    return actual


guards = 0
for order, a, b, i in itertools.product(itertools.permutations(names), range(3), range(3), range(1, 7)):
    if a == b:
        continue
    expected = {i: (order[a], order[b])}
    approved = (order[a], names.index(order[a])+27)
    transfer = (key, "give", a, b)
    rows = [(key, "carry", a, None)] + [(None, None, None, None)] * (i-1) + [transfer, (None, None, None, None)]
    poses = plan(order, approved, rows, expected)
    assert all(who == order[a] for who, _ in poses[:i])
    assert all(who == order[b] for who, _ in poses[i:])
    fail(lambda: plan(order, (approved[0], -99), rows, expected))
    fail(lambda: plan(order, (order[b], names.index(order[b])+27), rows, expected))
    fail(lambda: plan(order, approved, rows, {i+1: expected[i]}))
    fail(lambda: plan(order, approved, rows, {}))
    fail(lambda: plan(order, approved, [(key, "carry", None, None)] + rows, expected))
    fail(lambda: plan(order, approved, rows + [transfer], expected))
    guards += 7

# Independent numeric endpoint tolerance, ordered on exactly the picture
# clock. Relative camera zoom is excluded; single-frame interior slip and
# inactive/hidden matching arm must not be misread as correct endpoints.
def point(local, stage_origin, phi):
    x, y = local
    return (stage_origin[0]+math.cos(phi)*x-math.sin(phi)*y,
            stage_origin[1]+math.sin(phi)*x+math.cos(phi)*y)


def attached(hand, prop, seen):
    return seen and math.dist(hand, prop) < 1e-4


frames = 0
for count, angle, direction in itertools.product(range(48, 97), (-2.7, -.4, 0., .2, 2.1), (-1, 1)):
    take = [
        point((direction*(100+13*math.cos(f/13)), -142+9*math.sin(f/8)), (330+f/9, 865-f/10), angle+f/120)
        for f in range(count)
    ]
    assert all(attached(p, point((0, 0), p, angle), True) for p in take)
    mid = count//2
    assert sum(not attached(p, (p[0]+(.00021 if f==mid else 0), p[1]), True) for f,p in enumerate(take)) == 1
    assert sum(not attached(p, p, f!=mid) for f,p in enumerate(take)) == 1
    frames += count

print(f"linked prop: {examples+4} authored grammar cases; {guards} stable-owner/order cases; {frames} reference frame positions")
