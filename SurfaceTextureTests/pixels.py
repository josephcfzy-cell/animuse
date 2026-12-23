"""CPU rendering oracle: no model calls and no artistic rating."""
from pathlib import Path
import sys
from xml.etree import ElementTree as E
import numpy as np
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"ArtPipelineTests"))
from pixels import pixels

def ink(out,name,background):
    result=pixels(E.parse(out/(name+".svg")).getroot(),208,124)
    return np.max(np.abs(result.astype(np.int16)-background.astype(np.int16)),axis=2)>7

def main(out):
    poly=[(20,40),(120,18),(188,33),(167,86),(58,98),(16,73)]
    y,x=np.mgrid[:124,:208];x=x+0.5;y=y+0.5
    inside=np.ones(x.shape,dtype=bool)
    for (a,b),(c,d) in zip(poly,poly[1:]+poly[:1]):
        # ≤1 anti-aliasing sample outside a mathematical boundary pixel centre.
        inside &= (c-a)*(y-b)-(d-b)*(x-a)>=-np.hypot(c-a,d-b)
    paper=pixels(E.parse(out/"paper.svg").getroot(),208,124)
    for tip in ("stone-hatch","dry-rake","needle-spray"):
        reference=ink(out,tip,paper)
        assert (reference==ink(out,tip+"-reopen",paper)).all(),tip
        samples={}
        for variant in ("","-turn","-seed","-sparse"):
            m=ink(out,tip+variant,paper)
            assert np.count_nonzero(m & ~inside)==0,(tip,variant,"unrelated pixels")
            assert 0.001<m.sum()/inside.sum()<0.65,(tip,variant,"empty or flood fill")
            samples[variant]=int(m.sum())
            if variant:assert (m ^ reference).sum()>80,(tip,variant,"control unchanged")
        assert samples["-sparse"]<samples[""],(tip,samples)
        print(tip,samples,"distinguishable pixels; no out-of-region paint")
    print("PASS independent source polygon/CPU-pixel/reopen/retake checks; not a Metal or API-model run.")
if __name__=="__main__":main(Path(sys.argv[1]))
