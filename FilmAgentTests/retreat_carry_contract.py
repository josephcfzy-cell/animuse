#!/usr/bin/env python3
"""Independent stage/clock reference for a named recipient taking a short retreat."""
from fractions import Fraction as F
from math import floor

STAGE=1920
SAMPLE_24=24


def enable(actor, start, finish, donor_start, donor_end, n, *, same=True, authored_backstep=True, extra_control=False):
    # Broader blocking code also validates cast, scene identity and written poses.
    dx = finish-start
    outward=(-1,1)[actor]
    return (48<=n<=240 and same and authored_backstep and not extra_control and
            donor_start==donor_end and (start-donor_start)*outward>=18 and
            1<=dx*outward<=5 and 12<=finish<=88)


def exact_cubic_at(k,n):
    u=F(k,n-1)
    return u*u*(3-2*u)


def sample_native(t,n,first_x,last_x):
    left=max(0,min(n-1,floor(t)))
    right=min(n-1,left+1)
    ql=exact_cubic_at(left,n)
    qr=exact_cubic_at(right,n)
    return first_x+(last_x-first_x)*(ql+(qr-ql)*(t-left))


def stage_x(p):
    return F(p*STAGE,100)


def motor_proof(t,n,first,last,actual_root,prop,grip):
    return actual_root==sample_native(t,n,first,last) and prop==grip


count=0
for actor in (0,1):
    s,d=(41,59) if actor==0 else (59,41)
    direction=(-1,1)[actor]
    for distance in range(1,6):
        end=s+distance*direction
        for n in (48,49,60,72,96,145,179,240):
            assert enable(actor,s,end,d,d,n)
            assert not enable(actor,s,s-distance*direction,d,d,n)
            assert not enable(actor,s,end,d,d+direction,n)
            assert not enable(actor,s,end,d,d,n,same=False)
            assert not enable(actor,s,end,d,d,n,authored_backstep=False)
            assert not enable(actor,s,end,d,d,n,extra_control=True)
            assert not enable(actor,s,end,d,d,47)
            assert not enable(actor,s,end,d,d,241)
            assert not enable(actor,s,s+6*direction,d,d,n)
            first,last=stage_x(s),stage_x(end)
            assert sample_native(F(0),n,first,last)==first
            assert sample_native(F(n-1),n,first,last)==last
            assert sample_native(F(1,2),n,first,last)!=first+(last-first)*F(1,2*(n-1))**2*(3-2*F(1,2*(n-1)))
            previous=first
            for frame in range(n-1):
                for offset in (F(0),F(1,9),F(1,2),F(8,9)):
                    t=frame+offset
                    root=sample_native(t,n,first,last)
                    assert (root-previous)*direction>=0
                    grip=(root+37*direction,F(780)+exact_cubic_at(frame,n))
                    assert motor_proof(t,n,first,last,root,grip,grip)
                    assert not motor_proof(t,n,first,last,root+F(1,10),grip,grip)
                    assert not motor_proof(t,n,first,last,root,(grip[0]+1,grip[1]),grip)
                    previous=root
                    count+=1
print(f"PASS independent moving-held-prop/clock reference: {count} stage/frame witnesses, both directions and subframes; no Swift/API.")
