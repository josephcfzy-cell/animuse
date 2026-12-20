"""Independent rational/contact checks and source wiring; does not execute Swift."""
from fractions import Fraction as F
from itertools import product
from pathlib import Path
import re

root = Path(__file__).resolve().parents[1]
source = {name: (root / name).read_text() for name in [
    "Animuse/Core/RigidStage.swift",
    "Animuse/AI/StudioDynamicsArguments.swift",
    "Animuse/AI/StudioDynamicsPhrases.swift",
    "Animuse/AI/StudioDynamicsExecution.swift",
    "Animuse/AI/StudioSetup.swift",
    "Animuse/App/StudioToolSession.swift",
    "Animuse/App/AppModel+Chat.swift",
    "Animuse/UI/RigidStageSheet.swift",
    "NativeTests/PhysicsBakeAcceptanceTests.swift",
]}
core, args, phrases, execute, setup, session, chat, ui, native = source.values()
assert "(!followsKeys || (mass == 0" in core and "for i in moving" in core
assert "track.modifier == nil" in core and "key.motion == nil,key.easing == .linear" in core
assert "guard draft.layer(original.id) == original" in core
assert "let relative = b.velocity-a.velocity" in core
assert "moving.reduce(prescribedSpeed)" in core and "resolve(&items[a],&right" in core
assert "let segment = f-settings.first-1" in core and "let next = keyed.centers[segment+1]" in core
assert "items[keyed.index].center = remaining <= 1e-12 ? next" in core
assert "try requireKeyedTrack(a.x" in core and "try requireKeyedTrack(a.y" in core
assert "followsKeys:body.followsKeys" in execute and "colliders.filter(\\.followsKeys).count <= 1" in args
assert '.replacingOccurrences(of:"动",with:"keyed-")' in phrases
assert "StudioDynamics.claimsKeyedObstacle(prompt)" in setup and "exact.actions == plan.actions" in setup
assert "StudioDynamics.claimsKeyedObstacle(goal)" in session and "StudioDynamics.keyedObstacle(parsed.actions[0])" in session
assert "StudioDynamics.claimsKeyedObstacle(text)" in chat and "rigLiteral ?? keyedRigidPlan ?? latePlacement" in chat
assert 'isOn:$item.followsKeys' in ui and "PhysicsProposal.rigid(input,in:source" in ui
assert "testKeyedObstacleUsesIncomingVelocityAndPreservesOriginalTrack" in native
assert "XCTAssertEqual(report.firstImpact,13)" in native

# Independent impulse oracle in a moving solid's rest frame:
# v_out = wall_velocity - restitution * (v_in - wall_velocity).
# Equivalent to an impulse in world coordinates using only the movable
# inverse mass. Translation invariance and presentation order matter.
count = 0
for e, wall, speed, mass, shift, sign in product(
    [F(0),F(1,9),F(1,2),F(1)],[-140,-3,0,48,200],
    [7,12,35,65], [F(1,10),F(1),F(15),F(100)],[-100,0,215],[-1,1],
):
    wall += shift
    before = wall-sign*speed
    expected = wall+sign*e*speed
    # Independent scalar form of the existing pair solver.
    for moving_left in [False,True]:
        inv_a, inv_b = (1/mass,0) if moving_left else (0,1/mass)
        va, vb = (before,wall) if moving_left else (wall,before)
        contact_normal = -sign if moving_left else sign
        impulse = (1+e)*(-(vb-va)*contact_normal)/(inv_a+inv_b)
        got = va-impulse*contact_normal*inv_a if moving_left else vb+impulse*contact_normal*inv_b
        assert got == expected
        count += 1

# Coulomb-friction proxy oracle: tangential impulse is bounded by
# normal load; a stage-space moving plate can drag a descending puck.
contacts = 0
for e, friction, plate_speed, puck_speed, closing, mass in product(
    [F(0),F(1,2),F(1)],[F(0),F(1,5),F(1)],[-60,0,80],[-70,0,101],[9,50],[F(1,2),F(3)]
):
    vrel = puck_speed-plate_speed
    grip = friction*(1+e)*closing
    predicted = plate_speed + (max(0,abs(vrel)-grip) * (1 if vrel>=0 else -1))
    normal_impulse = (1+e)*closing*mass
    change = min(friction*normal_impulse,max(-friction*normal_impulse,-vrel*mass))
    assert puck_speed+change/mass == predicted
    contacts += 1

# Absolute segment interpolation with an abrupt velocity change, integer
# or NTSC frame clocks, nonzero global start, and varying subdivision.
substeps = 0
for rate, start, split, wall_speed in product(
    [F(12), F(24), F(24_000,1_001), F(30_000,1_001), F(120)],
    [0,13,48,500_000],
    [1,5,12,29],
    [F(15),F(55),F(95)],
):
    dt = 1/rate
    n = split + 8
    start_x = F(80)
    analytical = lambda frame: start_x + max(0,frame-(start+split))*dt*wall_speed
    endpoints = [analytical(start+r) for r in range(n+1)]
    velocities = [(b-a)/dt for a,b in zip(endpoints,endpoints[1:])]
    assert velocities == [F(0)]*split+[wall_speed]*8
    refs = {(f,F(0)):xy for f,xy in enumerate(endpoints)}
    for frame in range(n):
        a,b = endpoints[frame:frame+2]
        for q in (1,2,7,11):
            for j in range(1,q+1):
                left = 1-F(j,q)
                u = (F(frame)+F(j,q))*dt
                placed = b+(a-b)*left
                assert placed == start_x + max(0,u-split*dt)*wall_speed
                if j == q:
                    assert placed == refs[(frame+1,F(0))]
                substeps += 1

# Cross-check a constant-velocity swept box intersection against exact
# rational clipping of its centered segment by four half-planes; test
# crossing that has no overlap at either discrete endpoint.
def sweeps(start,end,bound):
    lo,hi = F(0),F(1)
    for u,v,r in zip(start,end,bound):
        d=v-u
        if not d:
            if abs(u)>=r:
                return False
            continue
        a,b = sorted((F(-r-u,d),F(r-u,d)))
        lo,hi = max(lo,a),min(hi,b)
    return lo<hi

def interval_event_oracle(start,end,bound):
    t={F(0),F(1)}
    for a,b,extent in zip(start,end,bound):
        if a!=b:
            t |= {F(edge-a,b-a) for edge in (-extent,extent) if 0 < F(edge-a,b-a) < 1}
    t=sorted(t)
    return any(all(abs(a+(b-a)*(lo+hi)/2)<r for a,b,r in zip(start,end,bound))
               for lo,hi in zip(t,t[1:]))

envelopes = 0
for x1,y1,x2,y2,w,h in product(range(-4,5),range(-3,4),range(-4,5),range(-3,4),[1,3],[1,2]):
    assert sweeps((x1,y1),(x2,y2),(w,h)) == interval_event_oracle((x1,y1),(x2,y2),(w,h))
    envelopes += 1
assert sweeps((-5,0),(5,0),(1,2))
assert not sweeps((-5,2),(5,2),(1,2))  # tangent, no strict overlap

body = re.compile(r"^(?:动[圆方斜]:0:0:0|[圆方斜转]:(?:0|[0-9.]+):-?[0-9.]+:-?[0-9.]+)$")
assert body.fullmatch("动方:0:0:0")
assert all(not body.fullmatch(token) for token in ["动方:1:0:0","动方:0:4:0","动转:0:0:0","动方:0:0:0:0"])
print(f"PASS source + independent numeric reference: {count} moving-contact impulses, {contacts} friction limits, "
      f"{substeps} exact substep samples, {envelopes} swept intervals; no Swift execution.")
