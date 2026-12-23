"""Independent SVG-appearance and localized-edit test. Does not execute source scripts.
Use only a trusted, local, self-contained vector artwork. Outputs numerical evidence, not an art grade.
"""
import argparse
from collections import Counter
from pathlib import Path

import sys
from xml.etree import ElementTree as ET

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Examples" / "Cinema"))
import render  # local librsvg/Cairo, no file or URL base
SVG = "{http://www.w3.org/2000/svg}"
DRAW = {"path", "rect", "circle", "ellipse", "line", "polygon", "polyline"}

def inventory(root):
    tags, drawable = Counter(), Counter()
    def visit(el, in_defs=False):
        tag=el.tag.split("}")[-1]
        in_defs = in_defs or tag == "defs"
        tags[tag] += 1
        if not in_defs and tag in DRAW: drawable[tag] += 1
        for child in el: visit(child, in_defs)
    visit(root)
    return tags,drawable

def pixels(node, width, height):
    # Never use the HTML/Node runtime on producer files.
    group=ET.Element(SVG+"g", {"id":"cam"})
    assert all(e.get("id")!="cam" for e in node.iter()), "input reserves ID cam"
    group[:] = list(node); node[:] = [group]
    render.setup(ET.tostring(node),width,height)
    return np.frombuffer(render.frame("[0,{}]")[1],dtype=np.uint8).reshape(height,width,4)

def metrics(src,dst):
    d=np.abs(src.astype(np.int16)-dst.astype(np.int16))
    return float(d.mean()),float((d.max(axis=2)>32).mean())

def compare(source,out,w,h,edit):
    assert 16<=w<=4096 and 16<=h<=4096
    raw=source.read_bytes()
    if len(raw)>2*1024*1024: raise ValueError("oversized test input")
    ref=ET.fromstring(raw); tags,draw=inventory(ref)
    print("original elements:",sum(tags.values()),"drawable outside defs:",sum(draw.values()),dict(draw))
    original=pixels(ref,w,h)
    changed=ET.fromstring(raw)
    selected=[e for e in changed.iter(SVG+"g") if e.get("id")==edit]
    assert len(selected)==1, "expected one source group"
    selected[0].set("opacity","0")
    old_hidden=pixels(changed,w,h)
    native,hidden,restored=[pixels(ET.parse(out/name).getroot(),w,h) for name in ["reopened.svg","hidden.svg","restored.svg"]]
    source_change=np.abs(original.astype(np.int16)-old_hidden.astype(np.int16)).max(axis=2)>8
    applied_change=np.abs(native.astype(np.int16)-hidden.astype(np.int16)).max(axis=2)>8
    assert source_change.sum()>=12, "pick a visibly different editable source group"
    assert applied_change.sum()>=12, "native edit invisible"
    diag={}
    for name,src,dst in [("open",original,native),("hidden",old_hidden,hidden)]:
        mae,bad=metrics(src,dst)
        roi_mae=float(np.abs(src.astype(np.int16)-dst.astype(np.int16))[source_change].mean())
        diag[name]=(mae,bad,roi_mae)
    union=(source_change|applied_change).sum()
    edit_iou=(source_change&applied_change).sum()/max(1,union)
    restore_ok=np.array_equal(native,restored)
    print(f"canvas {w}x{h}; premultiplied BGRA MAE, fraction pixels max-channel error >32, ROI MAE: {diag}; edit IoU: {edit_iou:.5f}; restored exact: {restore_ok}",flush=True)
    assert restore_ok, "open/hidden/open failed to return to identical composited pixels"
    # Fixed before measuring the private artwork. Capture local detail, not just gross silhouette.
    assert edit_iou>=.90, "local edit has the wrong footprint or affects unrelated pixels"
    for name,(mae,bad,roi_error) in diag.items():
        assert mae<=2.0 and bad<=.02 and roi_error<=8.0, (name,mae,bad,roi_error)
    print("PASS CPU SVG reopened raster + localized group opacity round trip. Not a Metal/device run, AI generation, or artistic rating.")

if __name__=="__main__":
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument("source",type=Path);ap.add_argument("output",type=Path)
    ap.add_argument("width",type=int);ap.add_argument("height",type=int);ap.add_argument("group")
    a=ap.parse_args()
    compare(a.source,a.output,a.width,a.height,a.group)
