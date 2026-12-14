#!/usr/bin/env python3
"""Interrupt, resume and independently decode 86,400 synthetic stress frames."""
import sys, subprocess, json
from pathlib import Path
from segments import interrupted, check
from hour import verify, make

base = Path(sys.argv[2]).resolve()
base.mkdir(parents=True,exist_ok=False)
sources = [make(base,i) for i in range(3)]
args = [Path(sys.argv[1]).resolve(),"--output",base/"out","--segment-seconds","300",*sources]
first = interrupted(args,2)
print("PASS interrupted after two verified 7200-frame spans", first[-1],flush=True)
with subprocess.Popen([*args,"--resume"],stdout=subprocess.PIPE,text=True) as child:
    events = []
    for ln in child.stdout:
        row=json.loads(ln)
        if row['event'] in ('span','completed'):
            print(ln.strip(),flush=True)
            events.append(row)
    check(child.wait()==0,'resume failed')
records=[r for r in events if r["event"]=="span"]
check(len(records)==12 and [r['reused'] for r in records]==[True,True]+[False]*10,records)
(base/"Spans.json").write_text(json.dumps(records,indent=2)+"\n")
verify(base/"out")
