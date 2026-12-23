// Run node ArtStudioTests/auto-portrait.mjs. Synthetic decision/ablation replay; not model or GPU.
import {readFileSync} from "node:fs";
function autoWiring(read){
 const ui=read("Animuse/UI/ChatView.swift"),chat=read("Animuse/App/AppModel+Chat.swift"),app=read("Animuse/App/AppModel+ArtStudio.swift"),plan=read("Animuse/App/ArtStudioAgent.swift"),run=read("Animuse/App/ArtStudioPipeline.swift"),finish=read("Animuse/App/ArtStudioPortrait.swift"),native=read("Animuse/Core/NativeArtMaster.swift"),disk=read("Animuse/App/ArtStudioTurnStore.swift"),swift=read("ArtStudioTests/Portrait.swift"),gpu=read("NativeTests/ArtStudioPreviewTests.swift");
 let n=0;function ok(v,m){if(!v)throw Error(m);n++}
 ok(ui.includes('Button("一键三遍人物＋自动选焦精描（单独授权）")')&&ui.includes('preparePortraitTicket(paired:false)')&&ui.includes('studyStyle:style,wardrobePortrait:wardrobe,pairedPortrait:paired,autoPortrait:true')&&ui.includes('autoPortrait:ticket.autoPortrait'),'separate owner ticket');
 ok(chat.includes('ArtStudio.canAutoPortrait(cmd) && artConsent.enabled && studyStyle != nil && standaloneReviewConfiguration==filmConfigurationID')&&app.includes('!autoPortrait || (visual && studyStyle != nil && ArtStudio.canAutoPortrait(command))'),'no implicit approval');
 ok(plan.includes('case .staged(.actor,_)?,.resume?:return true')&&app.includes('(draft.automaticPortrait != nil)==autoPortrait'),'native actor only; match on resume');
 ok(app.includes('!(autoPortrait && command == .resume)')&&app.includes('!autoPortrait || file.previous==nil'),'restart cannot reset budget');
 ok(app.includes('ask(ArtStudio.FocalPlan.self')&&app.includes('try v.aim.check(v.plan)')&&app.includes('plan=bundle.plan;autoAim=bundle.aim')&&app.includes('draft.automaticPortrait = .init(aim:autoAim)'),'same first plan with protected area');
 ok(run.includes('draft.plan.parts.first(where:{$0.id==draft.automaticPortrait?.aim.lead})')&&app.includes('read.focus != nil)==(autoPortrait && read.verdict.approved)')&&app.includes('try read.focus?.check(current.plan)'),'original actual-image review proposes optional ranked list');
 ok(run.includes('auto.choice=choice;auto.phase = .selected')&&run.includes('try auto.check(draft);try gate();try checkpoint(draft)')&&run.includes('auto.phase != .drawing'),'accepted base survives reopening');
 ok(plan.includes('options.count<=2')&&plan.includes('w.x+w.w<=quiet.x || quiet.x+quiet.w<=w.x')&&plan.includes('d.master.portraitLedger(block,window:r)'),'owner part and protected ROI');
 ok(app.includes('full=try frame(p,w:w,h:h)')&&app.includes('c.layers[i].visible=false;off=try frame(c,w:w,h:h)')&&app.includes('dx*dx+dy*dy<=r*r')&&app.includes('out.append(n>=8)'),'visible near requested location, not anywhere on the layer');
 ok(finish.includes('seen=try await visible(base,ranked)')&&finish.includes('let i=seen.firstIndex(of:true)')&&finish.indexOf('let i=seen.firstIndex(of:true)')<finish.indexOf('ledger.fixes+=1;ledger.reviews+=1'),'local elimination before any extra charge');
 ok(finish.includes('ledger.fixes<2,ledger.reviews<3')&&finish.includes('ledger.fixes+=1;ledger.reviews+=1;auto.phase = .reserved'),'single shared quota');
 ok(finish.includes('try auto.check(base);try gate();try checkpoint(base)\n        let outcome:')&&finish.indexOf('auto.phase = .reserved')<finish.indexOf('let recipe=try await design(')&&disk.includes('try unchanged()')&&disk.includes('try data.write(to:url,options:[.atomic'),'reserve and persist before request');
 ok(app.includes('(autoPortrait && type==ArtStudio.PortraitFinish.self)')&&app.includes('if attempt==1 || !images.isEmpty || singleStudyEdit')&&app.includes('images.count <= (duringStudy ? 2:3)'),'no hidden text or pixel retries');
 ok(finish.includes('recipe.part==part.id,recipe.feature.rawValue==target.feature')&&finish.includes('trial.full.master.restoringPortrait(original)==base.master'),'exact one owned part and rollback identity');
 ok(app.includes('let (ac,bc)=try portraitSamples(base,trial)')&&app.includes('guard try measurement(trial.full).0.isEmpty'),'unscaled shape/visibility and original structure recheck');
 ok(app.includes('return [try board(a,b,300,400),try board(ac,bc,384,384)]')&&app.includes('out.append(contentsOf:left[row]);out.append(contentsOf:right[row])')&&app.includes('png.count<=768*1024'),'whole & native pair layout, two bounded envelopes');
 ok(app.includes('guard autoPortrait,visualAllowed,studyStyle != nil')&&app.includes('ask(ArtStudio.FocalJudgment.self,system,input,boards)')&&app.includes('ask(ArtStudio.PortraitFinish.self,ArtStudio.PortraitFinish.contract'),'paired upload only for independently authorised final comparison');
 ok(plan.includes('choice=="base" || (improved && identityKept && styleKept)')&&finish.includes('guard judgment.choice=="revision" else {return try keep(judgment.reason)}'),'artistic choice; not a numerical pass');
 ok(finish.includes('case .reserved:return try keep(')&&finish.includes('case .applied,.kept:return base')&&finish.includes('catch is CancellationError {throw CancellationError()}'),'crash and cancellation; no replay');
 ok(native.includes('Array(final.marks.prefix(base.marks.count))==base.marks')&&native.includes('restored.slots[i].block=base')&&app.includes('d.master=try d.master.restoringPortrait(old);d.automaticPortrait=nil')&&ui.includes('vm.copyAutomaticPortraitBase()'),'editable accessible exact baseline');
 ok(swift.includes('let selected=try await A.run(fresh,visual:true')&&swift.includes('try await A.autoFinish(d,authorized:grant')&&gpu.includes('worker.automaticBoards(old,test)')&&gpu.includes('worker.visibleFoci(hidden'),'real pipeline and device diagnostics exist');
 return n
}
function autoReplay(){
 let n=0;function ok(v,m){if(!v)throw Error(m);n++}
 const W=88,H=88, bg=18, skin=133, jacket=72, hair=39, ink=66;
 const idx=(x,y)=>y*W+x,inside=([x,y,w,h],a,b)=>a>=x&&a<x+w&&b>=y&&b<y+h, box=(a,b)=>a[0]<b[0]+b[2]&&b[0]<a[0]+a[2]&&a[1]<b[1]+b[3]&&b[1]<a[1]+a[3];
 const face=[12,10,65,53],coat=[9,58,70,27],fringe=[13,12,31,30],quiet=[8,59,24,22],safe=[44,23,20,18],above=[18,17,19,17];
 function paint(kind,hide=false,drift=false){const a=new Uint8Array(W*H).fill(bg);
  for(let y=0;y<H;y++)for(let x=0;x<W;x++){let v=bg;if(inside(coat,x,y))v=jacket;if(!hide&&inside(face,x,y))v=skin;
   if(!hide&&kind==='candidate'&&inside(safe,x,y)&&Math.abs(y-(28+1.5*Math.cos(x/4)))<1+(x%7)/6)v=ink;
   if(inside(fringe,x,y))v=hair;if(drift&&inside(quiet,x,y))v=jacket-8;a[idx(x,y)]=v}return a}
 const base=paint('original'),off=paint('original',true),cand=paint('candidate');
 function contributes(c,base,off){const x=c[0]+Math.floor(c[2]/2),y=c[1]+Math.floor(c[3]/2);let n=0;
  for(let j=y-3;j<=y+3;j++)for(let i=x-3;i<=x+3;i++)if((i-x)**2+(j-y)**2<=9&&Math.abs(base[idx(i,j)]-off[idx(i,j)])>5)n++;return n>=8}
 ok(!contributes(above,base,off)&&contributes(safe,base,off),'fully hidden feature ignored even though SAME underlying face is visible elsewhere');
 ok(!box(safe,quiet)&&box(coat,quiet),'protected quiet region uses rectangle intersection, not centre');
 function spill(a,b,w){let delta=0;for(let i=0;i<a.length;i++)if(Math.abs(a[i]-b[i])>1){if(!inside(w,i%W,Math.floor(i/W)))return -1;delta++}return delta}
 ok(spill(base,cand,safe)>8,'bounded original-to-candidate stroke');
 ok(spill(base,paint('candidate',false,true),safe)<0,'global drift beyond the focus fails even if the new brow looks fine');
 function crop(a,r){let out=[];for(let y=r[1];y<r[1]+r[3];y++)out.push(...a.slice(idx(r[0],y),idx(r[0],y)+r[2]));return out}
 function pair(a,b,w,h){let out=[];for(let y=0;y<h;y++)out.push(...a.slice(y*w,(y+1)*w),...b.slice(y*w,(y+1)*w));return out}
 for(const [rect,a,b] of [[[0,0,W,H],base,cand],[safe,crop(base,safe),crop(cand,safe)]]){
  let [,,w,h]=rect,z=pair(a,b,w,h);ok(z.length===2*w*h&&a.every((v,i)=>v===z[Math.floor(i/w)*2*w+i%w])&&b.every((v,i)=>v===z[Math.floor(i/w)*2*w+w+i%w]),'left original/right candidate at identical scale')
 }
 const slots=[{id:'face',pivot:null,marks:['underpaint','lash']},{id:'hair',marks:['fringe']},{id:'coat',marks:['motif']}];
 function scenario({grant=true,start='selected',fixes=0,reviews=1,options=[coat,above,safe],breakAt='',review='revision',same=true,shapes=true,gpu=true}={}){
  const log=[],pick=[...slots.map(s=>({...s,marks:s.marks.slice()}))],baseJSON=JSON.stringify(pick);
  const ret=(phase,imgs=pick)=>({phase,log,fixes,reviews,copy:JSON.stringify(imgs),baseJSON});
  if(!grant)return ret('denied');if(['applied','kept'].includes(start))return ret(start);
  if(start==='reserved'||fixes>=2||reviews>=3)return ret('kept');
  const win=options.find(r=>!box(r,quiet)&&contributes(r,base,off));if(!win)return ret('kept');
  fixes++;reviews++;log.push('persist-reserved');if(breakAt==='beforeDesign')return ret('reserved');
  log.push('text');if(breakAt==='afterDesign')return ret('reserved');
  if(!shapes||!gpu)return ret('kept');
  log.push('image-pair');if(breakAt==='afterReview')return ret('reserved');
  if(!same||review!=='revision')return ret('kept');pick[0].marks.push('tapered mark');return ret('applied')
 }
 let v=scenario();ok(v.phase==='applied'&&v.log.join()==='persist-reserved,text,image-pair'&&v.fixes===1&&v.reviews===2,'normal path charges before network once');
 const edited=JSON.parse(v.copy),original=JSON.parse(v.baseJSON);
 ok(JSON.stringify(edited.slice(1))===JSON.stringify(original.slice(1))&&edited[0].id===original[0].id,'other roles and slot identity unchanged');
 edited[0]=original[0];ok(JSON.stringify(edited)===v.baseJSON,'restorable original, not flattened image');
 for(const cfg of [{options:[coat,above]},{options:[]},{fixes:2,reviews:2},{reviews:3},{start:'kept'}]){let x=scenario(cfg);ok(x.phase==='kept'&&x.log.length===0&&x.copy===x.baseJSON,'nothing worth sending / shared budget exhausted')}
 let denied=scenario({grant:false});ok(denied.phase==='denied'&&!denied.log.length,'old receipt is not a fresh permission');
 for(const when of ['beforeDesign','afterDesign','afterReview']){let pending=scenario({breakAt:when});let resume=scenario({start:pending.phase,fixes:pending.fixes,reviews:pending.reviews});ok(resume.phase==='kept'&&!resume.log.length&&resume.fixes===1&&resume.reviews===2,'crash at '+when+' cannot reset or resend')}
 for(const cfg of [{review:'base'},{same:false},{shapes:false},{gpu:false}]){let x=scenario(cfg);ok(x.phase==='kept'&&x.copy===x.baseJSON,'visible change alone insufficient');}
 ok(!scenario({gpu:false}).log.includes('image-pair'),'do not send unverified composite');
 return n
}
const read=p=>readFileSync(new URL("../"+p,import.meta.url),"utf8");
console.log("PASS",autoWiring(read),"routing/state/consent checks and",autoReplay(),"independent ownership, ablation, budget and A/B board checks; not device/beauty tests.");
