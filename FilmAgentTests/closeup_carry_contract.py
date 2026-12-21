#!/usr/bin/env python3
"""Independent reference: retaining a held item is distinct from framing it."""
from fractions import Fraction as Q

W,H=1920,1080
LENSES={"主角":0,"对手":1}


def close_mode(lens, receiver, *, directly_after=True, same_set=True, fixed_pose=True, explicit=False):
    if not directly_after or not same_set or not fixed_pose or LENSES.get(lens)!=receiver:
        return None
    return "gripInFrame" if explicit else "stageOnly"


def projected_in_frame(point, center, zoom):
    x,y=point
    cx,cy=center
    return abs((x-cx)*zoom)<W/2 and abs((y-cy)*zoom)<H/2


def check(mode,palm,pivot,corners,center,zoom):
    if mode is None or pivot != palm:
        return False
    if mode=="stageOnly":
        return True
    return all(projected_in_frame(point,center,zoom) for point in (palm,*corners))


checks=0
for receiver in (0,1):
    lens=("主角","对手")[receiver]
    assert close_mode(("对手","主角")[receiver],receiver) is None
    assert close_mode(lens,receiver,directly_after=False) is None
    assert close_mode(lens,receiver,same_set=False) is None
    assert close_mode(lens,receiver,fixed_pose=False) is None
    for zoom in (Q(1),Q(5,4),Q(8,5),Q(15,8),Q(12,5),Q(3)):
        for x in range(580,1173,29):
            for y in (600,660,720,780,840,900):
                p=(x,y)
                box=[(x+dx,y+dy) for dx in (-30,35) for dy in (-24,25)]
                for center in [(x,y),(x,y-(H/2)/zoom+1),(x,y-(H/2)/zoom-1)]:
                    assert check(close_mode(lens,receiver),p,p,box,center,zoom)
                    assert not check(close_mode(lens,receiver),p,(x+1,y),box,center,zoom)
                    agrees=check(close_mode(lens,receiver,explicit=True),p,p,box,center,zoom)
                    assert agrees == (center==(x,y))
                    checks+=1
print(f"PASS independent close-up framing/ownership reference: {checks} camera cases; clipped props cannot earn an in-frame result. No Swift or pixels.")
