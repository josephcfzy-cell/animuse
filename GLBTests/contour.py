"""Closed-form, renderer-independent reference for the mouth fixtures."""
import math

CASES = {
    "mouth-main": {"Animuse": 1},
    "mouth-point": {"Animuse": 1},
    "mouth-actions": {"Mainline Action": 1, "Smile": .5, "Narrow": .75},
    "mouth-actions-only": {"Mainline Action": 1, "Smile": .5, "Narrow": .75},
    "mouth-cage": {"Mainline Action": 1, "Smile": .5, "Narrow": .75},
}


def pin_position(label, time):
    # Vector warp: a Smart Bone rotates a bound center-vertex around
    # (180, 120), with an additional 10 px cage key in the mainline.
    radius = 20 + (10*time if label == "Mainline Action" else 0)
    angle = math.radians({"Mainline Action":10, "Smile":40, "Narrow":-20/.75}[label]*time)
    return 180 + radius*math.cos(angle), 120 + radius*math.sin(angle)


def reference(file, label, time):
    main = label in ("Mainline Action", "Animuse")
    dx = time * 10 if main else 0
    hand = time if main and file != "mouth-actions-only" else 0
    angle = 0 if file in ("mouth-actions-only", "mouth-point") else time/2
    if not main:
        angle = time/.5 if label == "Smile" else -time/.75

    def curve(top, u):
        v = 1 - u
        if top:
            x = v*v*155 + 2*u*v*(200+12*hand) + u*u*245
            y = 120 - 2*u*v*(24+20*angle)
        else:
            x = 245*v**3 + 3*v*v*u*234 + 3*v*u*u*166 + 155*u**3
            y = 120 + 3*v*v*u*(28+11*hand+6*angle) + 3*v*u*u*(28+4*hand+6*angle)
        return (x+dx, y)
    return curve


def compare(file, label, time, vertices):
    """In authored Y-down pixels. Use the right corner to discover where
    the two arcs join. No dependency on the writer's subdivision algorithm."""
    curve = reference(file, label, time)
    points = vertices[1:]
    split = min(range(len(points)), key=lambda i: math.dist(points[i], curve(False, 0)))
    assert 5 < split < len(points)-5
    worst = midpoint = 0
    for top, part in [(True, points[:split]), (False, points[split:])]:
        pairs = zip(part, part[1:] + [points[split if top else 0]])
        for i,(a,b) in enumerate(pairs):
            worst = max(worst, math.dist(a, curve(top, i/len(part))))
            m = ((a[0]+b[0])/2, (a[1]+b[1])/2)
            midpoint = max(midpoint, math.dist(m, curve(top,(i+.5)/len(part))))
    center = tuple(sum(p[k] for p in points)/len(points) for k in (0,1))
    worst = max(worst, math.dist(center, vertices[0]))
    assert worst < .001 and midpoint <= .101, (file, label, time, worst, midpoint)
    return worst, midpoint


def pixels(polygons):
    """Union of triangle rasters (or reference path), sampled at pixel centers."""
    mask = set()
    for path in polygons:
        for row in range(math.floor(min(p[1] for p in path)), math.ceil(max(p[1] for p in path))):
            y = row + .5
            cuts = sorted(a + (c-a)*(y-b)/(d-b)
                          for (a,b),(c,d) in zip(path,path[1:]+path[:1]) if (b>y) != (d>y))
            assert len(cuts) % 2 == 0
            for left, right in zip(cuts[::2],cuts[1::2]):
                mask.update((x,row) for x in range(math.ceil(left-.5), math.ceil(right-.5)))
    return mask
