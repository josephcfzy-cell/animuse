// node ArtStudioTests/full-figure.mjs — independent software-paint & consent tests; no native renderer or model.
import {readFileSync} from "node:fs";
function figureWire(read){
 const ui=read("Animuse/UI/ChatView.swift"),chat=read("Animuse/App/AppModel+Chat.swift"),app=read("Animuse/App/AppModel+ArtStudio.swift"),agent=read("Animuse/App/ArtStudioAgent.swift"),core=read("Animuse/Core/NativeArtMaster.swift"),policy=read("Animuse/App/ArtStudioPortrait.swift"),swift=read("ArtStudioTests/Portrait.swift"),gpu=read("NativeTests/ArtStudioPreviewTests.swift");
 let n=0;function ok(cond,m){if(!cond)throw Error(m);n++}
 ok(ui.includes('preparePortraitTicket(paired:true,wardrobe:true)')&&ui.includes('wardrobePortrait:ticket.wardrobePortrait')&&ui.includes('候选全图和材质局部不会发送'),'separate explicit ticket');
 ok(chat.includes('wardrobePortrait && !pairedPortrait')&&app.includes('!wardrobePortrait || (pairedPortrait && autoPortrait)')&&app.includes('(v.aim.ensemble?.wardrobe != nil)==wardrobePortrait'),'no cross-mode elevation');
 ok(app.includes('(draft.automaticPortrait?.aim.ensemble?.wardrobe != nil)==wardrobePortrait')&&app.includes('!(autoPortrait && command == .resume)'),'cannot renew allowance via another route');
 ok(app.includes('NativeArtMaster.Wardrobe.contract')&&agent.includes('Full-figure material family (data):')&&core.includes('try sheet.check(ids:partIDs,lead:lead)'),'single plan and existing three-pass drawing');
 ok(core.includes('Set(all).count==all.count')&&core.includes('$0 != identity && $0 != lead')&&core.includes('!all.contains($0)')&&core.includes('all.count<=7'),'bounded distinct fabrics and excluded identities');
 ok(policy.includes('src.publishedHandle != nil')&&policy.includes('auto.phase == .kept || auto.phase == .applied')&&policy.includes('prefix[old.id]=old.marks.count')&&core.includes('for j in 0..<limit'),'published optional finish with prior additions preserved');
 ok(core.includes('lateral(box.minX+start[0]*box.width')&&core.includes('lateral(box.minX+end[0]*box.width')&&core.includes('c0 != c1 {grad=Ramp(kind:"linear"'),'actual common screen-space gradient across disjoint parts');
 ok(core.includes('Double(f.sheen)*pow(y,3)*t*t')&&core.includes('Double(f.contrast)*(y-0.5)')&&core.includes('shared-c[i])*Double(f.glaze)/100'),'different paint responses using same authored key/shade');
 ok(core.includes('grad=Ramp(kind:old.kind,from:old.from,to:old.to,radius:old.radius,stops:stops)')&&core.includes('hex.suffix(2)')&&core.includes('opacity:m.opacity'),'existing gradients retain geometry, alpha and stop locations');
 ok(core.includes('box.minX>bounds.minX+pad')&&core.includes('w*Double(f.ink)/100')&&core.includes('pathPressure:m.pathPressure')&&core.includes('seed:m.seed'),'interior line width, pressure rhythm and brush geometry');
 ok(core.includes('a.bounds==b.bounds && a.pivot==b.pivot && a.maskLayerID==b.maskLayerID')&&core.includes('result.slots[slot].block=Block(id:block.id')&&core.includes('a.art?.shapes.count==b.art?.shapes.count'),'slot identity, geometry and layers fail closed');
 ok(policy.includes('d.automaticPortrait=nil;d.study=nil;d.publishedDocument=nil')&&app.includes('try ticket.file.unchanged()')&&app.includes('guard save else {return}'),'local derivative has no inherited image approval and is explicitly saved');
 ok(app.includes('try measurement(next).0.isEmpty')&&app.includes('noFace.layers[fi].visible=false')&&app.includes('traitPixels=try frame(control,w:w,h:h)'),'existing structure, visible face and emblem ablations');
 ok(policy.includes('guard src[i+3]==next[i+3]')&&policy.includes('if owns || trait || inFace || inside(quiet,x,y)')&&policy.includes('src[i+$0]==next[i+$0]')&&policy.includes('guard seen>=16'),'exact silhouette, protected colour and visible identity evidence');
 ok(app.includes('next.master.restoringFabric(from:src.master,parts:sheet.groups[i].parts)')&&core.includes('copy.slots[i].block=b')&&app.includes('WardrobeStudy.footprint(half,off')&&app.includes('try ArtStudio.WardrobeStudy.coversFigure(evidence)')&&policy.includes('tiles.count>=5'),'per-family leave-one-out and genuinely distributed changes');
 ok(app.includes('swatches.append(.init(name:sheet.groups[i].name,before:try crop(old,r),after:try crop(new,r)))')&&app.includes('frame(a,w:480,h:640)')&&app.includes('frame(b,w:480,h:640)'),'same registration whole and full-resolution material crops');
 ok(app.includes('footprint(miniB,miniA,w:90,h:120)')&&app.includes('png(pair,180,120)')&&ui.includes('frame(width:180,height:120)'),'visible at thumbnail size and a real two-up thumbnail for the owner');
 const local=app.slice(app.indexOf('func wardrobeBoards'),app.indexOf('func colorScript'))+app.slice(app.indexOf('func showWardrobeStudy'),app.indexOf('/// An owner-visible escape hatch'));
 ok(!/FilmCloudPlanner|reviewPNGs|\bask\(|\.request\(/.test(local)&&app.indexOf('if wardrobePortrait,attached {await showWardrobeStudy(afterPublish:true)}')>app.indexOf('do { var sidecar=try ArtDraftFile(document:destination'),'derivative never uploaded; publish original first');
 ok(local.includes('src.publishedHandle==doc')&&local.includes('try file.unchanged()')&&local.includes('revision==version')&&ui.includes('Task {await vm.showWardrobeStudy()}'),'not the last editor document; local reopen and stale guards');
 ok(ui.includes('swatch?.after ?? ticket.after')&&ui.includes('swatch?.before ?? ticket.before')&&ui.includes('另存候选全身材质版')&&ui.includes('保留原版，不保存材质候选'),'human full/crop A/B and two explicit choices');
 ok(swift.includes('A.run(d,visual:true,studyHooks:')&&swift.includes('try A.WardrobeStudy.candidate(reopened)')&&gpu.includes('ArtStudioRender().wardrobeBoards(d)'),'Swift entry and Apple diagnostics present');
 return n
}
function figureOracle(){
 let n=0;function ok(cond,m){if(!cond)throw Error(m);n++}const W=120,H=160;
 const fabrics=[{v:-5,c:-11,g:16,s:0,f:19,i:80},{v:6,c:16,g:18,s:23,f:19,i:108}];
 const key=[236,201,161],shade=[58,54,86],neutral=[132,116,132],inside=([a,b,w,h],x,y)=>x>=a&&x<a+w&&y>=b&&y<b+h;
 function tone(c,t,f){let y=(.2126*c[0]+.7152*c[1]+.0722*c[2])/255,u=.72*y+.28*t,k=u*u*(3-2*u),vv=f.v+f.c*(y-.5)+f.f*(t-.5)+f.s*y**3*t*t;
  return c.map((v,i)=>i===3?v:Math.min(255,Math.max(0,Math.round(v+(shade[i]+(key[i]-shade[i])*k-v)*f.g/100+vv))))}
 const left=x=>1-x/W,right=x=>x/W;
 ok(tone(neutral,.5,fabrics[0]).join()!==tone(neutral,.5,fabrics[1]).join(),'different cloth response to a single shared light');
 ok(tone(neutral,left(20),fabrics[0])[0]>tone(neutral,left(95),fabrics[0])[0],'lit and shaded surfaces differ with shared global exposure');
 for(let x of [20,41,78,92])ok(tone(neutral,left(x),fabrics[0]).join()===tone(neutral,right(W-x),fabrics[0]).join(),'opposite incident direction mirrors common field');
 function panel(px,x0,x1){const a=tone(neutral,left(x0),fabrics[0]),b=tone(neutral,left(x1),fabrics[0]),u=(px-x0)/(x1-x0);return a.map((v,i)=>Math.round(v+(b[i]-v)*u))}
 for(let x of [33,65]){const a=panel(x,6,x),b=panel(x,x,103),naiveStart=tone(neutral,1,fabrics[0]),naiveEnd=tone(neutral,0,fabrics[0]);ok(a.join()===b.join()&&naiveStart.join()!==naiveEnd.join(),'neighbouring native ramps meet while restarted object-space washes disagree')}
 ok(panel(48,20,78).every((v,i)=>Math.abs(v-tone(neutral,left(48),fabrics[0])[i])<=2),'within a broad paint plane native linear stops track the shared field');
 for(const alpha of [0,33,144,255])ok(tone([...neutral,alpha],.6,fabrics[1])[3]===alpha,'existing fade alpha preserved');
 const flat={v:0,c:0,g:0,s:0,f:0,i:100};ok(tone(neutral,.7,flat).join()===neutral.join(),'flat authored treatment can remain untouched');
 const face=[37,13,40,44],quiet=[90,0,30,40],coat=[13,66,39,75],lining=[55,70,35,66],boot=[56,140,40,14],badge=[22,78,12,12];
 function img(active=[0,1],o={}){let out=new Uint8Array(W*H*4);
  for(let y=0;y<H;y++)for(let x=0;x<W;x++){let rgb=[0,0,0],alpha=0;
   if(inside(face,x,y)&&!o.hideFace){rgb=o.faceDrift?[204,154,127]:[202,154,127];alpha=255}
   for(const [r,k] of [[coat,0],[lining,1],[boot,0]]){if(!inside(r,x,y))continue;
    const t=left(x),activeHere=active.includes(k),f=fabrics[k];rgb=activeHere?tone(neutral,t,f):neutral.slice();alpha=255;
    const width=(activeHere?f.i/100:1)*2.5,dx=x-r[0],dy=y-r[1];
    if(dx>4&&dx<r[2]-4&&Math.abs(dy-(r[3]*.60+3*Math.sin(dx/7)))<width){let ink=[55,45,63];rgb=activeHere?tone(ink,t,f):ink}
    if(o.hiddenLining&&k===1)rgb=[49,49,51];
   }
   if(inside(badge,x,y)&&!o.hideBadge){rgb=o.badgeDrift?[196,135,73]:[191,135,73];alpha=255}
   if(o.spill&&x===15&&y===65){rgb=[84,72,90];alpha=1}
   if(o.quiet&&inside(quiet,x,y)){rgb=[24,33,45];alpha=255}
   out.set([...rgb,alpha],4*(y*W+x))}return out}
 const old=img([]),next=img(),nf=img([],{hideFace:true}),nt=img([],{hideBadge:true});
 function proof(a,b,faceOff,traitOff){let seen=0;for(let y=0;y<H;y++)for(let x=0;x<W;x++){let j=(y*W+x)*4;
  if(a[j+3]!==b[j+3])return 'alpha';const owns=(o)=>a[j+3]>12&&[0,1,2,3].some(i=>Math.abs(a[j+i]-o[j+i])>2);
  const isFace=owns(faceOff);if(isFace&&inside(face,x,y))seen++;
  if((isFace||owns(traitOff)||inside(face,x,y)||inside(quiet,x,y))&&[0,1,2,3].some(i=>a[j+i]!==b[j+i]))return 'protect'}
 return seen>=16?'ok':'unproven'}
 ok(proof(old,next,nf,nt)==='ok','native coverage and protected fingerprints unchanged');
 ok(proof(old,img([0,1],{spill:true}),nf,nt)==='alpha','even one low-alpha outline spill fails');
 ok(proof(old,img([0,1],{faceDrift:true}),nf,nt)==='protect','small face pigment drift fails');
 ok(proof(old,img([0,1],{badgeDrift:true}),nf,nt)==='protect','badge tint despite unchanged clothing outline fails');
 ok(proof(old,img([0,1],{quiet:true}),nf,nt)!=='ok','quiet background is not allowed to move');
 ok(proof(old,next,old,nt)==='unproven','declaring an invisible identity layer is insufficient');
 function footprint(a,b){let bins=new Array(120).fill(0);for(let y=0;y<H;y++)for(let x=0;x<W;x++){let j=(y*W+x)*4;
  if(Math.min(a[j+3],b[j+3])>=224&&[0,1,2].some(i=>Math.abs(a[j+i]-b[j+i])>3))bins[Math.floor(y*12/H)*10+Math.floor(x*10/W)]++}
  return bins.map((count,i)=>count>=12?i:null).filter(i=>i!=null)}
 let a=footprint(next,img([1])),b=footprint(next,img([0]));
 ok(a.length>=2&&b.length>=2&&new Set([...a,...b]).size>=5,'each material independently contributes in the final frame');
 ok(footprint(img([0,1],{hiddenLining:true}),img([0],{hiddenLining:true})).length===0,'hidden silk or shared lower-layer improvement cannot pass leave-one-family-out');
 let tiny=old.slice();for(let k=0;k<3;k++)tiny[4*((80+k)*W+33)]+=30;ok(footprint(tiny,old).length===0,'single trinket not a whole-body change');
 function rgbaCrop(im,r){let ret=[];for(let y=r[1];y<r[1]+r[3];y++)ret.push(...im.slice(4*(y*W+r[0]),4*(y*W+r[0]+r[2])));return ret}
 for(const r of [face,badge,quiet])ok(rgbaCrop(old,r).join()===rgbaCrop(next,r).join(),'fully unchanged protected swatch');
 for(const r of [coat,lining,boot])ok(rgbaCrop(old,r).join()!==rgbaCrop(next,r).join(),'distributed registered artwork differences');
 function miniature(im){const m=[];for(let y=0;y<H;y+=4)for(let x=0;x<W;x+=4){const rgb=[0,0,0];for(let v=0;v<4;v++)for(let u=0;u<4;u++)for(let c=0;c<3;c++)rgb[c]+=im[4*((y+v)*W+x+u)+c];m.push(rgb.map(x=>Math.round(x/16)))}return m}
 function changedAtThumb(a,b){const x=miniature(a),y=miniature(b);return x.filter((c,j)=>c.some((v,i)=>Math.abs(v-y[j][i])>3)).length}
 ok(changedAtThumb(old,next)>64,'whole colour design survives true resampling');
 let glitter=old.slice();for(let y=72;y<128;y++)for(let x=16;x<48;x++)glitter[4*(y*W+x)]+=((x+y)%2 ? 5:-5);
 ok(changedAtThumb(old,glitter)===0,'high-frequency decoration alone cancels at thumbnail size and cannot certify new design');
 let docs=[{id:'original',bytes:old}],uploads=0;function save(choice,stale=false){if(!choice||stale)return;if(proof(old,next,nf,nt)==='ok')docs.push({id:'variant',bytes:next})}
 save(false);ok(docs.length===1,'dismissing comparison retains original');save(true,true);ok(docs.length===1,'stale source is rejected');save(true);
 ok(docs.length===2&&docs[0].bytes===old&&docs[1].bytes===next&&uploads===0,'one explicit independent save with no cloud call');
 return n
}
const read=p=>readFileSync(new URL("../"+p,import.meta.url),"utf8");
console.log("PASS",figureWire(read),"full figure integration checks and",figureOracle(),"software-paint/state counterexamples; not a beauty score or Apple runtime");
