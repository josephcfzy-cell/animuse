"""Source and scalar regression only; no Swift build, host render, LLM, or Metal."""
from math import acos, ceil, cos, isclose, pi
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
stage = (ROOT / "Animuse/App/DirectorStage.swift").read_text(encoding="utf-8")
wardrobe = (ROOT / "Animuse/Core/VectorPointAnimation.swift").read_text(encoding="utf-8")
exposure = (ROOT / "Animuse/Core/FilmExposureRenderer.swift").read_text(encoding="utf-8")
native = (ROOT / "NativeTests/DrawnVoiceFixture.swift").read_text(encoding="utf-8")
for text, fragments in (
    (stage, ("try FilmShotVersions.protectWardrobe(cut:cut,before:original,after:candidate)",
             "try protectWardrobe(cut:cut,before:project,after:candidate)",
             "ceil(clock.rate*LiveCloth.historyWindow)", "FilmExposureRenderer.meshTimes(project:before",
             "VectorPointPose(layer:other,pose:b)?.local", "200_000/max(1,commands)")),
    (wardrobe, ("let historyWindow = 0.35", "let span = min(historyWindow,time-keys[start].time)")),
    (exposure, ("func meshTimes(", "rollingNodes(clock,seconds:scan/p.frameRate)",
                "let nodes = rollingNodes(clock,seconds:seconds)")),
    (native, ("testRetakeRefusesLiveWardrobeLeakAfterAnOtherwiseExactCut",))
):
    for fragment in fragments:
        assert fragment in text, fragment


def place(frame, early=False):
    """Known X keys fall exactly back to their former value at the end."""
    first, peak, last = (24,30,34) if early else (24,43,47)
    if not first < frame < last:
        return 0.0
    if frame <= peak:
        return 55 * (0.5 - 0.5*cos(pi*(frame-first)/(peak-first)))
    return 55 * (0.5 + 0.5*cos(pi*(frame-peak)/(last-peak)))


def ripple(frame, rate, hold=False, early=False):
    # This clearance-free scalar fixture independently models the documented
    # sampled root position and damped ripple over its causal time interval.
    stop = 48 if hold else 0
    time = frame/rate
    samples = min(0.35,(frame-stop)/rate)
    if samples <= 0:
        return 0.0
    steps = ceil(samples*rate)
    h = samples/steps
    n = ceil(120*h)
    prior = place((time-samples)*rate,early)
    wave, speed = 0., 0.
    for i in range(1,steps+1):
        pos = place((time-samples+i*h)*rate,early)
        force = max(-7,min(7,-(pos-prior)*0.016/h))
        prior = pos
        for _ in range(n):
            speed += (900*(force-wave)-38*speed)*h/n
            wave += speed*h/n
    return wave


# A raw frame-only matrix equality check cannot catch the tail.
assert place(48) == 0 and abs(ripple(48,24)) > .2
assert ripple(48,24,hold=True) == ripple(48,24,early=True) == 0
assert isclose(ripple(62,24),0,abs_tol=1e-12)

# Exercise unrestricted temporal sample windows, larger than a shot-clamped
# export; the real renderer only trims them further at each cut marker.
checks = 0
for rate in (12,24_000/1001,24,25,30_000/1001,60,120,240):
    for cut in (range(0,48),range(33,83),range(800,840),range(1400,1440)):
        lead = range(max(0,cut.start-2),cut.start)
        tail = range(cut.stop,min(1440,cut.stop+ceil(.35*rate)+2))
        for angle in (.01,180,360):
            for n in (2,4,15,16):
                for phase in (-.5,0,.5):
                    for scan in (-1.,0.,1.):
                        raw = [phase-angle/720+angle/360*acos(1-2*(i+.5)/n)/pi for i in range(n)]
                        half = abs(scan)/2
                        fractions = [0,*raw]
                        if half:
                            extra = (n+1)//2
                            fractions += [raw[0]-half*i/extra for i in range(1,extra+1)]
                            fractions += [raw[-1]+half*i/extra for i in range(1,extra+1)]
                        assert all(abs(t) <= 1.5 for t in fractions)
                        # Monotone ranges: test the closest omitted frame on
                        # both sides. More distant omitted frames cannot overlap.
                        if lead.start > 0:
                            assert lead.start-1+max(fractions) < cut.start
                            checks += len(fractions)
                        if tail.stop < 1440:
                            assert tail.stop+min(fractions)-.35*rate > cut.stop-1
                            checks += len(fractions)
print(f"PASS source/scalar only: isolated wardrobe tail, held and early controls, "
      f"{checks} protection-horizon checks across rational clocks and shutter settings.")
