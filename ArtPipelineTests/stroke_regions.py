"""Isolate direct gradient and dashed stroke paint in a trusted source reference.
The native export has different shapes/ids; comparison is in image space only.
"""
import argparse
from pathlib import Path
from xml.etree import ElementTree as ET
import numpy as np
from pixels import SVG,pixels

def compare(source, exported, w, h):
    if not (16<=w<=4096 and 16<=h<=4096): raise ValueError("unsupported dimensions")
    data=source.read_bytes()
    if len(data)>2*1024*1024: raise ValueError("unsupported input size")
    expected=pixels(ET.fromstring(data),w,h)
    actual=pixels(ET.parse(exported).getroot(),w,h)
    err=np.abs(expected.astype(np.int16)-actual.astype(np.int16))
    found=0
    for name,eligible in [("gradient-stroke",lambda el:el.get("stroke","").startswith("url(#")),
                          ("dashed-stroke",lambda el:el.get("stroke-dasharray","none")!="none")]:
        tree=ET.fromstring(data)
        selected=[el for el in tree.iter(SVG+"path") if eligible(el)]
        if not selected:continue
        found+=1
        for el in selected:el.set("stroke","none")
        erased=pixels(tree,w,h)
        effect=np.abs(expected.astype(np.int16)-erased.astype(np.int16)).max(axis=2)
        hit=effect>16
        support=int(hit.sum())
        if support<12: raise ValueError(f"{name}: no meaningful visible reference stroke")
        mae=float(err[hit].mean())
        print(f"{name}: {len(selected)} authored paths, {support} distinguishable pixels, premultiplied BGRA mean error {mae:.5f}/255",flush=True)
        if mae>8.0: raise AssertionError(f"{name}: native-source regional error exceeds 8/255")
    if not found: raise ValueError("source has no directly declared gradient/dashed strokes")
    print("PASS declared stroke effects, visible footprints only (not an art rating).")

if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__);p.add_argument("source",type=Path);p.add_argument("native",type=Path)
    p.add_argument("width",type=int);p.add_argument("height",type=int)
    a=p.parse_args();compare(a.source,a.native,a.width,a.height)
