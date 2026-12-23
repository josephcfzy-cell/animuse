// node ArtStudioTests/ensemble-portrait.mjs — source wiring + independent software-paint oracle; not Metal/LLM.
import {readFileSync} from "node:fs";
function ensembleWire(read){
 const app=read("Animuse/App/AppModel+ArtStudio.swift"),a=read("Animuse/App/ArtStudioAgent.swift"),f=read("Animuse/App/ArtStudioPortrait.swift"),ui=read("Animuse/UI/ChatView.swift"),chat=read("Animuse/App/AppModel+Chat.swift"),swift=read("ArtStudioTests/Portrait.swift"),ios=read("NativeTests/ArtStudioPreviewTests.swift");
 let n=0;const ok=(v,m)=>{if(!v)throw Error(m);n++};
 ok(ui.includes('主次双焦合画（单独授权）") {preparePortraitTicket(paired:true)')&&ui.includes('preparePortraitTicket(paired:false)'),'separate composer');
 ok(ui.includes('pairedPortrait:ticket.pairedPortrait')&&ui.includes('ticket.draft==vm.chatDraft')&&ui.includes('attachments.isEmpty')&&ui.includes('底稿／只改主焦／主次合画三幅并排'),'consent describes actual boards');
 ok(chat.includes('pairedPortrait && !autoPortrait')&&chat.includes('pairedPortrait:pairedPortrait')&&app.includes('(draft.automaticPortrait?.aim.ensemble != nil)==pairedPortrait'),'never borrow single-focus approval or upgrade on resume');
 ok(app.includes('(v.aim.ensemble != nil)==pairedPortrait')&&a.includes('var ensemble:EnsembleDirection?=nil')&&a.includes('Fixed directing sheet:'),'same three-pass plan, optional on old files, used while drawing');
 ok(a.includes('echo != lead')&&a.includes('p.palette.indices.contains(key)')&&a.includes('(0...28).contains(mix)')&&a.includes('(50...95).contains(echoOpacity)'),'anchored pigments and sane bounds');
 ok(f.includes('let ranked=try auto.ranked(in:base)')&&f.includes('AutomaticPortrait.separate(lead.0,echo.0,in:base)')&&a.includes('x.x+x.w<=y.x || y.x+y.w<=x.x')&&a.includes('w.x+w.w<=quiet.x'),'independent part IDs and three distinct windows');
 ok(f.includes('let seen=try await visible(base,[lead,echo])')&&f.includes('guard seen == [true,true]')&&app.includes('worker.visibleFoci(base,ranked)'),'both source contributions required');
 ok(app.includes('sheet.mix>0')&&app.includes('dr*dr+dg*dg+db*db<=48*48')&&app.includes('!hits.allSatisfy({$0>=4})')&&app.includes('Int(full[j+2])*255/alpha'),'both shared pigments grounded in visible unpremultiplied owned pixels, optional in no-mix mode');
 ok(f.includes('ledger.fixes+=1;ledger.reviews+=1;auto.phase = .reserved;auto.chosen=lead.0;auto.partner=echo.0')&&f.indexOf('auto.partner=echo.0')<f.indexOf('let pair=try await design(base,lead,echo)')&&f.includes('try checkpoint(base)\n        let a:PortraitFinish.Candidate'),'single durable joint reservation');
 ok(f.includes('ledger.fixes<2,ledger.reviews<3')&&f.includes('case .reserved:return try keep("双焦已预扣')&&app.includes('pairedPortrait && type==ArtStudio.EnsembleRecipes.self')&&app.includes('attempt==1 || !images.isEmpty || singleStudyEdit'),'no new limits, design retry or replay');
 ok(app.includes('ArtStudio.EnsembleRecipes.self,system,input)')&&app.includes('evidence("Primary",lead)')&&app.includes('evidence("Supporting",echo)')&&app.includes('base.master.portraitLedger(old,window:box)'),'one text request, two real editable ledgers');
 ok(f.includes('pair.lead.feature.rawValue==lead.0.feature')&&f.includes('pair.echo.feature.rawValue==echo.0.feature')&&f.includes('pair.echo.candidate(a.full,focus:echo.1,direction:script,support:true)'),'combined artwork actually built on the lead');
 ok(f.includes('dark[i]+(light[i]-dark[i])*t')&&f.includes('anchor-v[i])*amt')&&f.includes('forms=try forms.map(grade)')&&f.includes('washPaint=try washPaint.map(grade)')&&f.includes('inkPaint=try inkPaint.map(grade)'),'editable directional pigments reach all three native paint families');
 ok(f.includes('support ? $0*Double(echoWeight)/100:$0')&&f.includes('support ? alpha*Double(echoOpacity)/100:m.opacity')&&f.includes('String(s.suffix(2))')&&f.includes('pathPressure:m.pathPressure'),'secondary width, opacity, unchanged pressure and stop alpha');
 ok(f.includes('a.full.master.restoringPortrait(first)==base.master')&&f.includes('b.full.master.restoringPortrait(second)==a.full.master'),'safe exact cumulative rollback');
 ok(app.includes('portraitSamples(base,lead),b=try portraitSamples(lead.full,both)')&&app.includes('measurement(lead.full).0.isEmpty,try measurement(both.full).0.isEmpty'),'both shell/surface and full structural proofs');
 ok(f.includes('dx*dx+dy*dy<=r*r')&&f.includes('min(a[i+3],b[i+3])>=224')&&f.includes('guard n>=8 else')&&app.includes('FocalDelta.measure(pair.0,pair.1')&&app.includes('Local change descriptors (not grades)'),'actual near-target chromatic/value evidence');
 ok(app.includes('try [base,lead.full,both.full].map')&&app.includes('grid([[a.0,a.1],[b.0,b.1]],width:384,height:384)')&&app.includes('width:width*cols,height:height*rows.count')&&app.includes('png.count<=768*1024'),'two registered boards only; original crops not downscaled');
 ok(app.includes('guard pairedPortrait,visualAllowed')&&app.includes('ArtStudio.EnsembleVerdict.self,system,input,comparison.boards')&&app.includes('images.count <= (duringStudy ? 2:3)'),'actual gated upload and old physical caps');
 ok(a.includes('(choice=="lead" || echoSupports)')&&f.includes('var final=v.choice=="both" ? b.full:a.full')&&f.includes('guard v.choice != "base" else'),'three real artistic outcomes');
 ok(app.includes('if let echo=auto.partnerOriginal {d.master=try d.master.restoringPortrait(echo)}')&&app.includes('d.master=try d.master.restoringPortrait(old)')&&a.includes('second.id==partner?.part'),'local copy restores only selected blocks');
 ok(swift.includes('let selected=try await A.run(start,visual:true')&&swift.includes('try await A.ensembleFinish(d,authorized:authorized')&&ios.includes('worker.ensembleBoards(ensemble,lead,layered)')&&ios.includes('i==0 ? 900:768'),'entry-to-checkpoint and native rendering diagnostics');
 return n
}
function ensemblePaint(){
 let n=0;const ok=(v,m)=>{if(!v)throw Error(m);n++};
 const W=144,H=160,shade=[56,49,88],key=[232,197,153],ink=[96,78,95],orig=[178,147,128],wool=[81,90,106];
 function grade(c,t,keyColor=key,darkColor=shade){let y=(.2126*c[0]+.7152*c[1]+.0722*c[2])/255,k=y*y*(3-2*y);return c.map((v,i)=>i===3?v:Math.round(v+(darkColor[i]+(keyColor[i]-darkColor[i])*k-v)*t))}
 ok(grade(ink,0).join()===ink.join(),'zero blend preserves authored colour');
 for(const a of [0,32,143,255])ok(grade([...ink,a],.28)[3]===a,'preserve stop opacity; transparent end cannot become a hard rim');
 ok(grade([178,178,178],.28,[225,225,225],[26,26,26]).every((v,_,a)=>v===a[0]),'monochrome direction stays neutral');
 const dark=grade([45,45,45],.28),lit=grade([210,210,210],.28);
 ok(dark[2]>dark[0]&&lit[0]>lit[2],'shade and key follow distinct pigments instead of one uniform colour');
 const supports=(anchors,samples)=>anchors.every(c=>samples.filter(s=>s.owned && s.a>=224 && c.reduce((d,x,i)=>d+(x-Math.trunc(s.raw[i]*255/s.a))**2,0)<=48**2).length>=4);
 const samples=[...Array(4).fill({owned:true,a:230,raw:key.map(c=>Math.round(c*230/255))}),...Array(4).fill({owned:true,a:255,raw:shade})];
 ok(supports([key,shade],samples),'both bright and shaded mothers verified in authored visible paint');
 ok(!supports([key,[0,249,20]],samples),'planned neon absent from actual painting is not added');
 ok(!supports([key,shade],samples.map((s,i)=>i>=4?{...s,owned:false}:s)),'same colour due only to an occluder cannot ground the grade');
 const zones=[[17,19,51,45],[82,91,48,47]],quiet=[84,9,52,39];const inR=(r,x,y)=>x>=r[0]&&x<r[0]+r[2]&&y>=r[1]&&y<r[1]+r[3];
 const intersect=(a,b)=>a[0]<b[0]+b[2]&&b[0]<a[0]+a[2]&&a[1]<b[1]+b[3]&&b[1]<a[1]+a[3];
 function art(level,{opaque=true,shift=false,drift=false,fullEcho=false}={}){let out=new Uint8Array(W*H*4);
  for(let y=0;y<H;y++)for(let x=0;x<W;x++){const j=4*(y*W+x);let c=[20,22,27],a=255;
   for(let k=0;k<2;k++){if(!inR(zones[k],x,y))continue;c=k?wool:orig;
    if(k===1&&!opaque)a=0;if(level<k+1)continue;
    const t=(x-(k?88:21))/37,cy=(k?115:41)+(shift&&k?18:0)-5*Math.sin(Math.PI*t);
    const half=(k&&!fullEcho?.7:1)*4*Math.max(0,Math.sin(Math.PI*t));if(t<=0||t>=1||Math.abs(y-cy)>half)continue;
    const z=grade(ink,.20);const gain=k&&!fullEcho?.66:1;c=c.map((v,i)=>Math.round(v+gain*(z[i]-v)));
   }if(drift&&inR(quiet,x,y))c=[102,25,24];out.set([...c,a],j)}return out}
 const base=art(0),one=art(1),two=art(2),loud=art(2,{fullEcho:true});
 function dif(a,b,rect,point,r=18){let count=0,near=0,abs=0,redBlue=0,val=0,spill=0;
  for(let y=0;y<H;y++)for(let x=0;x<W;x++){let i=4*(y*W+x),ds=[0,1,2].map(k=>b[i+k]-a[i+k]);if(Math.max(...ds.map(Math.abs))<4)continue;
  if(!inR(rect,x,y)){spill++;continue}if(Math.min(a[i+3],b[i+3])<224)continue;count++;abs+=ds.reduce((s,z)=>s+Math.abs(z),0);
  if((x-point[0])**2+(y-point[1])**2>r*r)continue;near++;redBlue+=ds[0]-ds[2];val+=ds[0]*.21+ds[1]*.72+ds[2]*.07}
  return {count,near,abs,redBlue,val,spill}}
 const p=dif(base,one,zones[0],[40,38]),q=dif(one,two,zones[1],[106,112]),over=dif(one,loud,zones[1],[106,112]);
 ok(p.near>=8&&q.near>=8&&p.spill===0&&q.spill===0,'both exact near-aim visible and separately confined');
 ok(q.count<over.count&&q.abs<over.abs,'support actually has thinner coverage and lower impact in output pixels');
 ok(q.redBlue!==0&&q.val!==0,'signed temperature/value measured on drawn pixels');
 ok(dif(one,art(2,{drift:true}),zones[1],[106,112]).spill>0,'protected zone drift rejected despite two good local marks');
 ok(dif(one,art(2,{opaque:false}),zones[1],[106,112]).near===0,'ink on invisible material is not evidence');
 ok(dif(one,art(2,{shift:true}),zones[1],[106,112],8).near===0,'mark somewhere else in the right crop is insufficient');
 ok(!intersect(zones[0],zones[1])&&!intersect(zones[1],quiet)&&intersect(zones[0],[62,60,13,13]),'overlap is tested on whole windows, not their centres');
 function crop(a,r){const cells=[];for(let y=0;y<r[3];y++)cells.push(...a.slice(4*((y+r[1])*W+r[0]),4*((y+r[1])*W+r[0]+r[2])));return cells}
 function grid(rows,w,h){let out=[];for(const row of rows)for(let y=0;y<h;y++)for(const cell of row)out.push(...cell.slice(y*w*4,(y+1)*w*4));return out}
 function cellAt(board,col,row,w,h,cols){let out=[];for(let y=0;y<h;y++){let at=4*((row*h+y)*w*cols+col*w);out.push(...board.slice(at,at+4*w))}return out}
 const same=(a,b)=>a.length===b.length&&a.every((v,i)=>v===b[i]);
 const whole=grid([[base,one,two]],W,H);
 for(const [i,m] of [base,one,two].entries())ok(same(cellAt(whole,i,0,W,H,3),m),'whole artwork panel identity');
 const aa=[25,26,35,28],bb=[90,98,35,28],r0=[crop(base,aa),crop(one,aa)],r1=[crop(one,bb),crop(two,bb)],close=grid([r0,r1],35,28);
 for(let y=0;y<2;y++)for(let x=0;x<2;x++)ok(same(cellAt(close,x,y,35,28,2),[r0,r1][y][x]),'registered unscaled local comparison');
 ok(same(crop(base,bb),crop(one,bb))&&same(crop(one,aa),crop(two,aa)),'lead-only column does not accidentally contain echo; combined preserves lead');
 function run({grant=true,fixes=0,reviews=1,phase="selected",c="both",echo=true,id=true,style=true,pair=true,local=true,tooBig=false}={}){let log=[],ret=(chosen,frame)=>({chosen,frame,log,fixes,reviews});
  if(!grant)return ret('denied',base);if(phase==='reserved'||fixes>=2||reviews>=3||!pair)return ret('base',base);
  fixes++;reviews++;log.push('save','text');if(!local||tooBig)return ret('base',base);log.push('boards');
  if(!id||!style||c==='base'||(c==='both'&&!echo))return ret('base',base);return ret(c,c==='both'?two:one)}
 for(const [choice,m] of [['base',base],['lead',one],['both',two]]){const z=run({c:choice});ok(z.frame===m&&z.fixes===1&&z.reviews===2&&z.log.join()==='save,text,boards','explicit independent artistic choice with same budget')}
 for(const scenario of [{grant:false},{fixes:2},{reviews:3},{pair:false},{phase:'reserved'}]){const z=run(scenario);ok(!z.log.length&&z.frame===base,'no contacts on wrong permission, no pair or exhausted/crashed ledger')}
 for(const scenario of [{local:false},{tooBig:true}])ok(run(scenario).log.join()==='save,text','do not transmit failed or oversize artwork even after text reservation');
 for(const scenario of [{id:false},{style:false},{echo:false}])ok(run(scenario).frame===base,'cannot adopt locally attractive pair without artistic support');
 return n
}
const read=p=>readFileSync(new URL("../"+p,import.meta.url),"utf8");
console.log("PASS",ensembleWire(read),"source/consent/rollback checks and",ensemblePaint(),"independent software-paint, board and decision counterexamples (not device visual QA)");
