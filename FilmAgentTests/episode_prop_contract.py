#!/usr/bin/env python3
"""Independent source/ledger reference, not an execution of Swift or the model."""
from copy import deepcopy
from dataclasses import dataclass,replace
from hashlib import sha256
from json import dumps
from uuid import UUID

BOOK=UUID(int=1)
OTHER_BOOK=UUID(int=2)
KEY=UUID(int=3)
HOLDER=UUID(int=4)
RECIPIENT=UUID(int=5)
SAME_NAME_OTHER_ID=UUID(int=6)


@dataclass(frozen=True)
class Prop:
    book:UUID
    identity:UUID
    key:str
    origin:int
    last:int
    art:tuple
    ink:str
    holder:UUID

    def paint_digest(self):
        return sha256(dumps((self.art,self.ink),separators=(",",":")).encode()).digest()


def continue_prop(bank, book, episode, wanted, shots):
    candidates=[row for row in bank if row.book==book and row.key.encode()==wanted.encode()]
    if len(candidates)!=1:
        raise ValueError("exact proven prop")
    prior=candidates[0]
    if prior.last!=episode-1 or not shots or shots[0][0]!=prior.holder:
        raise ValueError("expected stable first actor")
    holder=prior.holder
    for owner,recipient,verified_exchange in shots:
        if holder!=owner or (recipient!=owner and not verified_exchange):
            raise ValueError("unsupported handoff")
        holder=recipient
    return replace(prior,last=episode,holder=holder)


def refuses(fn):
    try: fn()
    except ValueError: return
    raise AssertionError("continued an unverified handoff")


base=Prop(BOOK,KEY,"铜钥匙",1,1,((0,0),(7,0),(9,3),(0,4)), "#C9A85A",HOLDER)
frozen=deepcopy(base)
for start in range(1,13):
    a=replace(base,origin=start,last=start)
    b=continue_prop([a],BOOK,start+1,"铜钥匙",[(HOLDER,HOLDER,False)])
    c=continue_prop([b],BOOK,start+2,"铜钥匙",[(HOLDER,RECIPIENT,True),(RECIPIENT,RECIPIENT,False)])
    assert c.holder==RECIPIENT and c.origin==a.origin and c.identity==a.identity
    assert c.paint_digest()==a.paint_digest()
    refuses(lambda: continue_prop([b],BOOK,start+2,"铜钥匙",[(SAME_NAME_OTHER_ID,SAME_NAME_OTHER_ID,False)]))
    refuses(lambda: continue_prop([b],BOOK,start+2,"铜钥匙",[(HOLDER,RECIPIENT,False)]))
    refuses(lambda: continue_prop([b],BOOK,start+2,"铜钥匙",[(HOLDER,RECIPIENT,True),(HOLDER,HOLDER,False)]))
    refuses(lambda: continue_prop([b],BOOK,start+1,"铜钥匙",[(HOLDER,HOLDER,False)]))
    refuses(lambda: continue_prop([b],BOOK,start+3,"铜钥匙",[(HOLDER,HOLDER,False)]))
    refuses(lambda: continue_prop([b],OTHER_BOOK,start+2,"铜钥匙",[(HOLDER,HOLDER,False)]))
    refuses(lambda: continue_prop([b],BOOK,start+2,"钥匙",[(HOLDER,HOLDER,False)]))
    refuses(lambda: continue_prop([b,replace(b,identity=UUID(int=99))],BOOK,start+2,"铜钥匙",[(HOLDER,HOLDER,False)]))
    assert a==replace(frozen,origin=start,last=start)
    assert replace(a,ink="#000000").paint_digest()!=a.paint_digest()
    assert replace(a,art=tuple(reversed(a.art))).paint_digest()!=a.paint_digest()
print("PASS independent episode prop ledger: held identity, source-only art, explicit measured handoff and 96 rejected variants. No Swift/API.")
