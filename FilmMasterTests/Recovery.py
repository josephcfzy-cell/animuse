#!/usr/bin/env python3
"""Cancel a real master, damage just one saved clip, resume, and decode."""
import json, os, selectors, signal, subprocess, sys, time, zipfile
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1] / 'ReelRenderTests'))
import verify as base

def run(cli,source,out,options,ok):
    args=[str(cli),'--master','--output',str(out),*options,str(source)]
    proc=subprocess.run(args,capture_output=True,text=True,timeout=180)
    base.check((proc.returncode==0)==ok,(proc.stdout,proc.stderr))
    return [json.loads(line) for line in proc.stdout.splitlines()]

def main(cli,source,root):
    root.mkdir(parents=False)
    interrupted, uninterrupted=root/'resume',root/'fresh'
    command=[str(cli),'--master','--recover-cuts','--output',str(interrupted),str(source)]
    deadline=time.monotonic()+120
    seen=[]
    with subprocess.Popen(command,stdout=subprocess.PIPE,stderr=subprocess.PIPE,bufsize=0) as worker:
        with selectors.DefaultSelector() as selector:
            selector.register(worker.stdout,selectors.EVENT_READ)
            while len(seen)<2 and time.monotonic()<deadline:
                if not selector.select(timeout=0.5): continue
                line=worker.stdout.readline()
                if not line: break
                event=json.loads(line)
                if event['event']=='master_cut': seen.append(event)
            if worker.poll() is None: worker.send_signal(signal.SIGTERM)
        left,error=worker.communicate(timeout=30)
        base.check(worker.returncode==130 and len(seen)==2 and b'"stopped"' in left,(seen,left,error))
    target=interrupted/'Animuse-Master.mp4'
    base.check(not target.exists(),'interrupted master must not publish')
    caches=list(interrupted.glob('.animuse-slices-*'))
    base.check(len(caches)==1,'one private recovery namespace')
    cache=caches[0]
    first,second=cache/'0.mp4',cache/'1.mp4'
    base.check(first.is_file() and second.is_file(),'both reported records really persisted')
    hashes=[base.sha(first),base.sha(second)]
    sentinel=interrupted/'keep.txt'; sentinel.write_text('unrelated')
    checkpoint=interrupted/'master-recovery.json'
    receipt=checkpoint.read_bytes()
    run(cli,source,interrupted,['--resume','--half'],False)
    different=root/'Different.animuse-pack'
    with zipfile.ZipFile(source) as before, zipfile.ZipFile(different,'w',compression=zipfile.ZIP_STORED) as after:
        for name in before.namelist():
            src=before.read(name)
            if name=='project.json':
                doc=json.loads(src); doc['name']='different source identity'; src=json.dumps(doc).encode()
            after.writestr(name,src)
    run(cli,different,interrupted,['--resume'],False)
    base.check([base.sha(first),base.sha(second)]==hashes and checkpoint.read_bytes()==receipt and not target.exists(),
               'mismatched input/settings touched saved private parts')
    damaged=bytearray(first.read_bytes())
    damaged[len(damaged)//2]^=0x21
    first.write_bytes(damaged)
    resume_rows=run(cli,source,interrupted,['--resume'],True)
    segments=[r for r in resume_rows if r['event']=='master_cut']
    base.check(len(segments)==5 and not segments[0]['reused'] and segments[1]['reused'],
               ('one corrupted cut must rerender, intact cut must reuse',segments))
    base.check(sentinel.read_text()=='unrelated' and not cache.exists(),'unrelated files survive cleanup')
    fresh=run(cli,source,uninterrupted,['--recover-cuts'],True)
    base.check(fresh[-1]['kind']=='master' and fresh[-1]['frames']==75 and all(not x.get('reused',False) for x in fresh),
               'fresh recoverable master succeeds')
    comparison=uninterrupted/'Animuse-Master.mp4'
    base.check(base.timing(comparison,75,29)==base.timing(target,75,29),'decoded end timings match')
    base.check(len(base.hashes(target))==75 and base.hashes(target)==base.hashes(comparison),
               'fresh/recovered full decoded frames differ')
    samples=base.sample(75,29)
    a,b=base.pcm(target,samples),base.pcm(comparison,samples)
    base.check(a==b and len(a)==samples*2,'fresh/recovered stereo samples differ')
    stable=base.sha(target)
    run(cli,source,interrupted,['--resume'],False)
    base.check(stable==base.sha(target),'completed target overwritten')
    # The continuous renderer remains a separate, opt-out path. Only compare
    # full decoded audio; the independently encoded pictures can differ.
    ordinary=root/'ordinary'
    run(cli,source,ordinary,[],True)
    base.check(not (ordinary/'master-recovery.json').exists() and
               base.pcm(ordinary/'Animuse-Master.mp4',samples)==a,'normal --master audio or staging changed')
    report=dict(stoppedAfter=len(seen),repaired=1,reused=sum(r['reused'] for r in segments),
                sameDecodedFrames=75,sameDecodedStereoFrames=samples,
                staleSettingsRejected=True,staleSourceRejected=True,completedNotOverwritten=True)
    (root/'proof.json').write_text(json.dumps(report,indent=2)+'\n')
    print('PASS master recovery',json.dumps(report,sort_keys=True))

if __name__=='__main__':
    main(*(Path(x).resolve() for x in sys.argv[1:]))
