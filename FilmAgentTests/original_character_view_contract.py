#!/usr/bin/env python3
"""Independent raw-geometry and source oracle for opt-in original angle art.
No Swift, provider request, device renderer, identity model or rating is run.
"""
from collections import Counter
from itertools import product
from pathlib import Path

repo=Path(__file__).resolve().parents[1]
art=(repo/"Animuse/App/DirectorArt.swift").read_text()
service=(repo/"Animuse/App/ProductionAgent.swift").read_text()
validator=art.split("struct OriginalViewIdentity",1)[1].split("/// Advisory on the final attempt",1)[0]
for anchor in (
    "func requireOriginalViewIdentity(", "pairedTurn:Bool = false",
    "depth(old.limb) != depth(new.limb)",
    "let model=try artPainter(original,angle:nil),current=try artPainter(revised,angle:angle)",
    '("upper head",try viewBand(head', '("upper torso",try viewBand(body',
    '("lower torso",try viewBand(body', "covered(palette,by:b)*100 >= count*sourcePercent",
    "covered(proposal.palette,by:a)*100 >= proposal.count*viewPercent",
    "sourcePercent:Int = 45,viewPercent:Int = 55",
    "head.frontMouths != nil", "eyes>=sourceEyes",
    "contour.contains(painter[top].slot)", "active.distance(substrate)>=14",
    "verifyOriginalArtQuality(revised,head:head,body:torso,painter:current)",
):
    assert anchor in validator, anchor
draw=service.split("func drawActorAngle(",1)[1].split("func redrawOriginalActor(",1)[0]
base=service.split("func redrawOriginalActor(",1)[1].split("struct DirectorShotRepair",1)[0]
for anchor in (
    "let strict=board.originalLook != nil", "try DirectorDrawing.originalViewModelSheet(original)",
    "drawing.pieces.contains(where:{ $0.declaresEyeGroups || $0.eyeGroups != nil })",
    "try DirectorDrawing.requireOriginalViewIdentity(parts,against:original,angle:view.angle,pairedTurn:paired)",
    "validate:{ try validateAngleInk(takeFront($0)) }", "validate:{ try validateAngleInk(take($0)) }",
):
    assert anchor in draw, anchor
assert draw.index("declaresEyeGroups")<draw.index("result.map { $0.withEyes(nil) }")
for anchor in (
    "existingAngles:[DirectorBoard.ActorAngle:[DirectorPart]] = [:]", "if board.originalLook != nil",
    "try repaired.validateAngle(retained,against:parts)",
    "try DirectorDrawing.requireOriginalViewIdentity(retained,against:parts,angle:angle,pairedTurn:continuous)",
    "try validateParts(take($0).parts)", "try validateParts(takeInk($0))",
):
    assert anchor in base, anchor

skin=(171,128,103)
hair=(58,72,111)
hair_shadow=(29,45,82)
old_coat=(86,108,163)
old_shadow=(53,70,123)
old_dark=(41,55,99)
old_shade=(25,32,68)
other=(218,134,59)
eye_white=(239,225,193)
eye_dark=(19,21,27)


def delta(a,b):
    return max(abs(x-y) for x,y in zip(a,b))


def rect(x0,y0,x1,y1):
    return ((x0,y0),(x1,y0),(x1,y1),(x0,y1))


def covers(poly,point):
    # Standalone ray intersections; fixtures are simple written polygons, so
    # odd parity and the native nonzero winding give the same interior.
    x,y=point
    crossings=0
    for a,b in zip(poly,poly[1:]+poly[:1]):
        if (a[1]>y)!=(b[1]>y):
            at = a[0]+(b[0]-a[0])*(y-a[1])/(b[1]-a[1])
            crossings += at>x
    return crossings%2==1


def visible(stack,p):
    return [row for row in stack if covers(row[3],p)]


def band(stack,owner,box,limits):
    x0,y0,w,h=box
    samples=Counter()
    for i,j in product(range(18),range(12)):
        x=x0+w*(.12+.76*(i+.5)/18)
        y=y0+h*(limits[0]+(limits[1]-limits[0])*(j+.5)/12)
        painted=visible(stack,(x,y))
        if painted and painted[-1][0]==owner:
            samples[painted[-1][2]]+=1
    return samples


def match(a,b,old_pct=.45,new_pct=.55):
    def broad(s):
        n=sum(s.values())
        return [k for k,v in s.items() if v>=max(10,(12*n+99)//100)]
    def proportion(s,allowed):
        return sum(n for ink,n in s.items() if any(delta(ink,c)<=36 for c in allowed))/sum(s.values())
    return min(sum(a.values()),sum(b.values()))>=32 and proportion(a,broad(b))>=old_pct and proportion(b,broad(a))>=new_pct


def rect_pose(sx,tx,mode):
    # Only horizontal foreshortening. Different front and rear silhouettes
    # can preserve actual material family and its vertical registration.
    def t(p):
        return tuple((x*sx+tx,y) for x,y in p)
    top_shape=((-47,2),(-48,35),(-40,53),(43,52),(50,29),(43,1)) if mode=="rear" else rect(-50,0,50,48)
    head=[
        ("head",0,skin if mode!="rear" else (102,83,73),t(rect(-50,0,50,100))),
        ("head",1,hair,t(top_shape)),
        ("head",2,hair_shadow,t(rect(9,6,46,46))),
    ]
    body=[
        ("body",0,old_coat,t(rect(-55,88,55,238))),
        ("body",1,old_shadow,t(rect(11,100,55,158))),
        ("body",2,old_dark,t(rect(-55,161,55,238))),
        ("body",3,old_shade,t(rect(16,168,55,238))),
    ]
    return (
        head+body,
        {"head":(-50*sx+tx,0,100*sx,100),"body":(-55*sx+tx,88,110*sx,150)},
        t,
    )


def bands(pose):
    stack,boxes,_=pose
    return [
        band(stack,"head",boxes["head"],(.05,.42)),
        band(stack,"body",boxes["body"],(.14,.50)),
        band(stack,"body",boxes["body"],(.50,.86)),
    ]


master=rect_pose(1,0,"profile")
known=bands(master)
runs=0
for sx,tx,mode in product((.64,.72,.83,1.0,1.22,1.33,1.45),(-180,-31,0,23,98,166),("front","rear")):
    p=rect_pose(sx,tx,mode)
    check=bands(p)
    assert all(match(a,b) for a,b in zip(known,check)), (sx,tx,mode)
    paint,boxes,t=p
    # Material exists below the new opaque surface but is not visible there.
    occluded=(paint+[("body",4,other,t(rect(-56,90,56,239)))],boxes,t)
    assert not match(known[1],bands(occluded)[1])
    assert not match(known[2],bands(occluded)[2])
    # Swap the costume's accent/colour across vertical bands, not horizontally.
    misplaced=(paint+[("body",4,other,t(rect(-56,163,52,240)))],boxes,t)
    assert match(known[1],bands(misplaced)[1]) and not match(known[2],bands(misplaced)[2])
    replaced_hair=(paint+[("head",5,other,t(rect(-52,1,52,41)))],boxes,t)
    assert not match(known[0],bands(replaced_hair)[0])
    runs+=5

def eyes(stack,eyespecs):
    found=0
    for x0,y0,w,h,first,end in eyespecs:
        count=0
        for x,y in product(range(4),repeat=2):
            seen=visible(stack,(x0+(x+.5)*w/4,y0+(y+.5)*h/4))
            if len(seen)>=2 and seen[-1][0]=="head" and first<=seen[-1][1]<end and seen[-2][0]=="head":
                count+=delta(seen[-1][2],seen[-2][2])>=14
        found+=count>=2
    return found

eyechecks=0
for left,right,height in product(range(-22,-12,2),range(12,21,2),range(51,62,2)):
    primary=rect_pose(1,0,"front")[0]
    left_range=(left,height,10,8,10,12)
    right_range=(right,height,10,8,12,14)
    original=primary+[
        ("head",10,eye_white,rect(left,height,left+10,height+8)),
        ("head",11,eye_dark,rect(left+4,height+2,left+8,height+7)),
        ("head",12,eye_white,rect(right,height,right+10,height+8)),
        ("head",13,eye_dark,rect(right+4,height+2,right+8,height+7)),
    ]
    assert eyes(original,(left_range,))==1
    assert eyes(original,(left_range,right_range))==2
    hidden=original+[("head",14,skin,rect(right-1,height-1,right+11,height+9))]
    assert eyes(hidden,(left_range,right_range))==1
    thermal=primary+[("head",10,skin,rect(left,height,left+10,height+8))]
    assert eyes(thermal,(left_range,))==0
    eyechecks+=4

kinematics=0
for before,after,turn,shift in product((0,2,3),(0,2,3),(False,True),(0.04,0.12,0.17)):
    # A finite neutral landmark comparison only applies to chains present
    # in both pictures; the declared depth is protected on actual turns.
    accepted=(not turn or before==after) and (not (before and after) or shift<=.13)
    expected={
        True: {(0,0):True,(2,2):shift<=.13,(3,3):shift<=.13},
        False: {(a,b):not(a and b) or shift<=.13 for a,b in product((0,2,3),repeat=2)},
    }[turn].get((before,after),False)
    assert accepted==expected
    kinematics+=1

print(f"original angle source/oracle: {runs} visible silhouette/palette cases; {eyechecks} front-eye coverage cases; {kinematics} optional/turn landmark probes")
