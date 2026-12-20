"""Source links and an independent FK oracle. No Swift, app, API or build."""
from cmath import exp
from math import radians, sin
from pathlib import Path

base = Path(__file__).resolve().parents[1]


def wired(path, *tokens):
    text = (base / path).read_text(encoding="utf-8")
    cursor = 0
    for token in tokens:
        cursor = text.index(token, cursor) + len(token)


# A strip the model drew wrong is rigid, never a refused actor: its chain is
# eased or dropped in DirectorDrawing.chain, and only a valid one is a trail.
wired("Animuse/App/DirectorArt.swift", "trail:trail?.mirrored", "struct Trail:Decodable",
      '"trail":{"points"', "DirectorDrawing(pieces:pieces).parts()", "tolerance: chainTolerance",
      "made.valid(from: pivot, in: bounds)", "return points.count == 3 ? limb(2) : nil",
      "p.limb ?? p.trail?.points", '["尾", "衣带"].contains(p.part) && (1...100).contains(p.trail?.flex',
      "Self.chain(coordinates, from: part.pivot, in: bounds)", "part.withTrail(")
wired("Animuse/App/DirectorStage.swift", "8192-anatomy.count", "part.skinChain.map",
      "trail.chain.valid(from:", "director:trail:flex:", "director:trail:root",
      "director:trail:middle", "static func trailNotes(", "layer.art == part.art",
      "abs(weight-value)<1e-9", "bone.parentID == parent", "channel.keys.map(",
      "bind = try drawingBind(", "let shadow = reusingShadow ?? p.layers.count",
      "if reusingShadow == nil", "let limb = driver.skinChain",
      "layer.weightOverrides = Dictionary", "drawnTrails[label] = .init(", "drawnLimbs[label] = chain",
      "if let trail = rig.drawnTrails[label]", "Double(segment)*0.55*gain",
      "value:target-previous", "if let chain = rig.drawnLimbs[label],chain.count >= 2",
      "rig.drawnTrails.values.flatMap", "hold(&p.bones[index].anim.rotation)")
wired("Animuse/App/AppModel+FilmAgent.swift", "let specification = DirectorDrawing.instructions",
      "client.ask(DirectorDrawing.Speaking.self", "client.ask(DirectorDrawing.self",
      "worker.compile(script", "try DirectorStage.trailNotes(", "filmAgent.steps.append(note)",
      "guard createDocument(film")
wired("FilmAgentTests/main.swift", "DrawnTrailFixture.data", "try await drawnTrailChecks()")

# Use complex numbers for FK rather than Swift's angle/transform helpers.
# Mirrored fixture strip, two and three segments, both material types,
# all 100 stiffness settings. Root absolute + child deltas must land on
# the independently oriented tip; no counter-rotating layer is needed.
samples = 0
worst = 0.0
for sign in [-1, 1]:
    for knots in [[(-105, -300)], [(-90, -306), (-137, -294)]]:
        controls = [complex(sign*x, y) for x, y in [(-37, -327), *knots, (-186, -303)]]
        vectors = [b-a for a, b in zip(controls, controls[1:])]
        assert min(map(abs, vectors)) >= 8
        assert all((b*a.conjugate()).real >= 0 for a, b in zip(vectors, vectors[1:]))
        for flex in range(1, 101):
            for amplitude in (10, 19):
                for frame in range(25):
                    phase = frame/4
                    absolute = [sign*amplitude*sin(phase-j*flex*0.0055) for j in range(len(vectors))]
                    relative = [absolute[0]] + [b-a for a, b in zip(absolute, absolute[1:])]
                    assert max(map(abs, relative[1:])) < 11
                    target = sum(v*exp(1j*radians(a)) for v, a in zip(vectors, absolute))
                    heading = 1+0j
                    tip = 0j
                    for v, angle in zip(vectors, relative):
                        heading *= exp(1j*radians(angle))
                        tip += v*heading
                    worst = max(worst, abs(target-tip))
                    samples += 1
assert worst < 1e-10 and samples == 20000
print(f"trail source links + independent reference: {samples} FK samples; max delta {worst:.3g} units")
