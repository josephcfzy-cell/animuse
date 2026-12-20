#!/usr/bin/env python3
"""Independent after-transfer stage-space witness cases; not Swift or rendered pixels."""
from dataclasses import dataclass, replace
from fractions import Fraction as F
from math import hypot
from uuid import UUID

KEY=UUID(int=1)
GIVER=UUID(int=2)
RECEIVER=UUID(int=3)


@dataclass(frozen=True)
class Picture:
    time: F
    key: UUID
    owner: UUID
    grip: tuple
    pivot: tuple
    rotation: F
    scale: F
    visible: bool
    camera_center: tuple
    camera_zoom: F

    def project(self, xy):
        return tuple((x-c)*self.camera_zoom for x,c in zip(xy,self.camera_center))


def gap(p, q):
    return hypot(*(a-b for a,b in zip(p,q)))


def specimen(cut, duration, direction, origin, withdrawal=False):
    # Synthetic sampling grid: integer picture times and explicit ray/half
    # witnesses. Actual renderer must use its native exposure schedule.
    owner=GIVER if withdrawal else RECEIVER
    for i in range(duration):
        for ray in (F(-1,8),F(0),F(1,8),F(1,2)):
            elapsed=F(i)+ray
            t=(cut+elapsed)/24
            hand=(origin+direction*elapsed*elapsed/F(213),F(850)+elapsed/F(13))
            # Deliberate hard lens change; it must not be read as a grip jump.
            yield Picture(t,KEY,owner,hand,hand,F(4),F(3,4),True,(960,540) if i==0 else (740,515),
                          F(1) if i==0 else F(6,5))


def proof(pictures, owner):
    return bool(pictures and all(q.key==KEY and q.owner==owner and q.visible and
                q.rotation==pictures[0].rotation and q.scale==pictures[0].scale and
                gap(q.grip,q.pivot)<1e-4 for q in pictures))


def weld_world_seam(outgoing, incoming):
    return (outgoing.owner==incoming.owner and outgoing.key==incoming.key and
            gap(outgoing.grip,incoming.grip)<=0.25)


def edited(p, index, **change):
    q=list(p)
    q[index]=replace(q[index],**change)
    return q


cases=0
for cut in (48,73,96,179,278,430):
    for span in (3,12,24,48,72,120):
        for direction in (-1,1):
            for withdrawal in (False,True):
                views=list(specimen(cut,span,direction,720,withdrawal))
                owner=GIVER if withdrawal else RECEIVER
                other=RECEIVER if withdrawal else GIVER
                assert proof(views,owner)
                entering=views[1]
                departing=replace(entering,time=entering.time-F(1,24),camera_center=(480,390))
                assert weld_world_seam(departing,entering)
                assert gap(departing.project(departing.pivot),entering.project(entering.pivot))>40
                a,b=departing.grip
                assert not weld_world_seam(replace(departing,grip=(a+F(26,100),b)),entering)
                assert gap(views[3].project(views[3].pivot),views[4].project(views[4].pivot))>40
                for f in (0,len(views)//2,len(views)-1):
                    p=views[f]
                    x,y=p.pivot
                    for edit in (
                        dict(pivot=(x+1,y)),dict(pivot=(x,y-F(3,5))),dict(key=UUID(int=10)),
                        dict(owner=other),dict(visible=False),dict(rotation=p.rotation+1),
                        dict(scale=p.scale-F(1,5)),
                    ):
                        assert not proof(edited(views,f,**edit),owner)
                        cases+=1
                # A subframe-only corrupted placement passes picture-center
                # checks yet fails when the actual chosen ray is checked.
                q=edited(views,2,pivot=(views[2].pivot[0]+8,views[2].pivot[1]))
                assert proof([p for p in q if (p.time*24).denominator==1], owner)
                assert not proof(q, owner)
print(f"PASS independent held-prop reference: {cases} negative stage-space, ownership and transform samples; no Swift, pixels or API.")
