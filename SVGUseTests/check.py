"""Real native editable project, save/reopen, then independent source-vs-export CPU pixels."""
from pathlib import Path
import subprocess,sys,tempfile,json
from xml.etree import ElementTree as E
import numpy as np
ROOT=Path(__file__).resolve().parents[1];sys.path.insert(0,str(ROOT/'ArtPipelineTests'))
from pixels import metrics,pixels
probe=Path(sys.argv[1]).resolve()
raw=(ROOT/'SVGUseTests/reuse.svg').read_text()
header='<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 400 240">'
def svg(body):return header+body+'</svg>'
def run(s,edit,mode,d):
 d.mkdir();src=d.parent/(d.name+'.svg');src.write_text(s)
 r=subprocess.run([str(probe),str(src),str(d),'400','240',edit,mode]+(['--move-instance'] if mode=='accept' else []),capture_output=True,text=True)
 if r.returncode:raise AssertionError((d.name,r.stdout,r.stderr[-800:]))
def im(node):return pixels(node,400,240)
with tempfile.TemporaryDirectory() as td:
 td=Path(td);out=td/'normal';run(raw,'west','accept',out)
 ref=im(E.fromstring(raw))
 target=E.fromstring(raw); next(el for el in target.iter() if el.get('id')=='west').set('opacity','0')
 refhide=im(target)
 native,hidden,restore=[im(E.parse(out/n).getroot()) for n in ['reopened.svg','hidden.svg','restored.svg']]
 assert np.array_equal(native,restore)
 a=np.max(np.abs(ref.astype('i2')-refhide.astype('i2')),axis=2)>12
 b=np.max(np.abs(native.astype('i2')-hidden.astype('i2')),axis=2)>12
 iou=np.count_nonzero(a&b)/np.count_nonzero(a|b)
 print('open',metrics(ref,native),'hide',metrics(refhide,hidden),'instance edit IoU',iou)
 moved=E.fromstring(raw);n=next(el for el in moved.iter() if el.get('id')=='west');n.set('transform','translate(17 9)')
 drift=metrics(im(moved),im(E.parse(out/'moved.svg').getroot()))
 print('translated independent instance',drift);assert drift[0]<1.2
 assert metrics(ref,native)[0]<1.2 and metrics(refhide,hidden)[0]<1.2 and iou>.97
 proj=json.loads((out/'editable.animuse').read_text()); assert not proj.get('assets') and len({l['id'] for l in proj['layers']})==len(proj['layers'])
 assert all(any(l['name']==name for l in proj['layers']) for name in ['west','east','round-seal','wide-seal'])
 def wrap(defs,tail):return svg('<defs>'+defs+'</defs>'+tail)
 leaf='<path id="a" d="M1 1L8 1L4 8Z"/>'
 bad=[
  wrap(leaf,'<use href="remote.svg#a"/>'),wrap(leaf,'<use href="data:image/svg+xml,test"/>'),
  wrap(leaf,'<use href="#a" onload="n"/>'),wrap(leaf,'<use href="#no"/>'),
  wrap(leaf,'<use href="#a" width="9"/>'),wrap(leaf,'<use href="#a"><circle r="3"/></use>'),
  wrap(leaf+leaf,'<use href="#a"/>'),wrap(leaf+'<g id="unused"><path d="???"/></g>','<use href="#a"/>'),
  wrap('<g id="a"><use href="#a"/></g>','<use href="#a"/>'),
  wrap('<g id="a"><use href="#b"/></g><g id="b"><use href="#a"/></g>','<use href="#b"/>'),
  wrap('<g id="a"><image href="x"/></g>','<use href="#a"/>'),
  wrap('<symbol id="a" viewBox="0 0 8 8" overflow="scroll"><circle r="3"/></symbol>','<use href="#a" width="32" height="24"/>'),
  wrap('<symbol id="a" viewBox="0 0 8 8" overflow="visible"><circle r="3"/></symbol>','<use href="#a"/>'),
  wrap(leaf,'<use href="#a" transform="skewX(20)"/>'),wrap(leaf,'<use href="#a" style="filter:url(#x)"/>'),
  wrap(leaf,'<use href="#a" opacity="1.3"/>'),wrap('<g id="a"></g>','<rect width="10" height="10"/><use href="#a"/>'),
  wrap('<g id="a" stroke-opacity=".3"><circle r="4"/></g>','<use href="#a"/>'),
  wrap(leaf,'<use href="#a" x="5%"/>'),wrap(leaf,'<use href="#a" x="inf"/>'),
  wrap(leaf+'<g id="b">'+'<use href="#a"/>'*16+'</g>','<use href="#b"/>'*17),
  svg('<g id="a"><circle r="4"/></g><use href="#a"/>'),
  wrap('<g id="a"><script>ignore</script></g>','<use href="#a"/>'),
  wrap('<g id="a">'+'<g>'*17+'<circle r="4"/>'+'</g>'*17+'</g>','<g>'*15+'<use href="#a"/>'+'</g>'*15),
 ]
 bad.extend([
  wrap('<path id="a" d="M0 0 '+('L8 5 '*1700)+'Z"/>','<use href="#a"/>'*130),
  wrap('<g id="a">'+('<circle r="2"/>'*12)+'</g>','<use href="#a"/>'*190),
  wrap(leaf+''.join('<g id="k'+str(i)+'"><use href="#'+('a' if i==0 else 'k'+str(i-1))+'"/></g>' for i in range(8)),'<use href="#k7"/>'),
  wrap(leaf,'<use href="#a" id="__animuse_use_viewport_1"/>'),
 ])
 bad.extend([
  wrap('<g id="unused"><use href="#unused"/></g>'+leaf,'<use href="#a"/>'),
  wrap('<g id="unused"><use href="external.svg#a"/></g>'+leaf,'<use href="#a"/>'),
 ])
 run(wrap(leaf+'<g id="unused"><ellipse cx="10" cy="10" rx="5" ry="2"/></g>','<g id="west"><rect width="16" height="8" fill="#227766"/></g>'),'west','accept',td/'unplaced')
 run(wrap(leaf+'<symbol id="unused" viewBox="0 0 24 18"><circle cx="6" cy="6" r="3"/></symbol>','<use id="west" href="#a"/>'),'west','accept',td/'oneofmany')
 run('<svg xmlns="http://www.w3.org/2000/svg" xmlns:note="urn:local:note" viewBox="0 0 400 240"><defs><linearGradient id="g"><stop offset="0" stop-color="#FFFFFF"/><stop offset="1" stop-color="#223344"/></linearGradient></defs><g id="west"><rect width="50" height="30" fill="url(#g)"/></g></svg>','west','accept',td/'legacy')
 for i,s in enumerate(bad):run(s,'west','reject',td/('fail'+str(i)))
 # Exact bounded positive control. Each copy has its own editable subtree.
 many=wrap(leaf,'<g id="west">'+''.join('<use x="'+str(10+(i%16)*16)+'" y="'+str(12+(i//16)*12)+'" href="#a"/>' for i in range(256))+'</g>')
 run(many,'west','accept',td/'boundary')
 print('PASS',len(bad),'atomic refusals; duplicate independent vectors, not linked aliases or images')
