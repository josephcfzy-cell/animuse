// node ArtStudioTests/portrait-finish.mjs — no model, build, Apple frameworks or screenshots.
import {readFileSync} from "node:fs";
function portraitWire(read){
 const u=read("Animuse/UI/ChatView.swift"),m=read("Animuse/App/AppModel+ArtStudio.swift"),a=read("Animuse/App/ArtStudioAgent.swift"),m0=read("Animuse/App/AppModel.swift"),s=read("Animuse/App/ArtStudioPortrait.swift"),n=read("Animuse/Core/NativeArtMaster.swift"),c=read("Animuse/Core/NativeCharacterDetails.swift"),f=read("Animuse/Core/NativeFacialDetails.swift"),chat=read("Animuse/App/AppModel+Chat.swift"),manifest=read("Animuse.xcodeproj/project.pbxproj"),run=read("ArtStudioTests/run.sh"),sw=read("ArtStudioTests/Portrait.swift"),ios=read("NativeTests/ArtStudioPreviewTests.swift");
 let nOK=0;function ok(b,m){if(!b)throw Error(m);nOK++}
 ok(u.includes('Button("人物近景精描（部件＋画面位置）")')&&a.includes('.portraitFinish(String(parts[0]),x,y,intent)')&&chat.includes('await runArtStudio(cmd, visual:artConsent.enabled'),'typed route');
 ok(a.includes('(0...100).contains(x),(0...100).contains(y)')&&a.includes('intent.utf8.count>800'),'owner window');
 ok(m.includes('draft.kind == .actor,draft.complete,!draft.needsVisualPass,draft.publishedHandle==document')&&m.includes('guard portraitComparison==nil'),'published owner');
 ok(n.includes('b.maxX>window.minX,b.minX<window.maxX')&&n.includes('prefix(12).map(\\.index)')&&m.includes('portraitLedger(original,window:box)'),'actual nearby native shapes');
 ok(m.includes('ask(ArtStudio.PortraitFinish.self,spec,input)')&&m.includes('guard !portraitUsed,part.id==focus.id')&&chat.includes('!artConsent.enabled || standaloneReviewConfiguration == filmConfigurationID'),'default text only and bounded requests');
 ok(s.includes('f.target==part')&&s.includes('NativeFacialDetails.expand(f,canvasWidth:w,canvasHeight:h,record:fill)')&&f.includes('record?(d,r.palette[i],(alpha*100).rounded()/100)'),'actual curated face curves');
 ok(s.includes('(2...8).contains(f.density)')&&s.includes('NativeCharacterDetails.expand(f,canvasWidth:w,canvasHeight:h,record:fill)')&&c.includes('record?(d,palette[color],Double(pct)/100)'),'same colored hair/fold marks as native SVG');
 ok(s.includes('last.color.hasSuffix("00")')&&s.includes('opacity<=0.65')&&s.includes('let tip=p.first?.first,let end=p.last?.last')&&s.includes('p.joined().contains'),'alpha wash and expressive tapered ink');
 ok(s.includes('marks.count<=NativeArtMaster.Pass.touchUp.allowance')&&s.includes('marks.count+src.marks.count<=128')&&s.includes('Array(result.shapes.prefix(prior.shapes.count))==prior.shapes'),'old paint, IDs and budgets');
 ok(s.includes('apply(under+[first]+inkPaint)')&&s.includes('b.maxX<=Double(window.x+window.w)')&&s.includes('b.maxY<=Double(window.y+window.h)'),'shell isolates actual internal design and confines even hidden geometry');
 ok(m.includes('surface.layers.removeAll{!keep.contains($0.id)}')&&m.includes('ink.maskLayerID=nil;ink.art=overlay')&&m.includes('delta.layers=[ink]'),'obtain independent unclipped additions and prior coverage');
 ok(m.includes('try frame(base,w:w,h:h),after=try frame(next,w:w,h:h),flat=try frame(shell,w:w,h:h)')&&m.includes('try frame(surface,w:w,h:h),extra=try frame(delta,w:w,h:h)'),'five actual full-resolution composites');
 ok(s.includes('try window.verify(original,full,width:w,height:h)')&&s.includes('a>3 && surface[i+3]<224')&&s.includes('visible>=8,inner>=4'),'no leakage; inner color contributes');
 ok(m.includes('return (try crop(before),try crop(after))')&&m.indexOf('if let focus=portraitFocus {\\n                guard let imgs'.replace('\\n','\n'))<m.lastIndexOf('let candidate=try final.master.project()')&&u.includes('newer ? ticket.after:ticket.before'),'same native pixels for human A/B');
 ok(u.includes('vm.finishPortrait(ticket.id,save:false)')&&u.includes('vm.finishPortrait(ticket.id,save:true)')&&m.includes('guard save else {return}')&&m.includes('try ticket.file.unchanged()')&&m.includes('revision==ticket.revision'),'explicit publish with stale source fence');
 ok(m.includes('createDocument(result,carryingChat:true)')&&m.includes('side.write(final)')&&m0.includes('portraitComparison=nil')&&u.includes('vm.portraitComparison=nil'),'separate editable master and no stale cross-task pictures');
 ok(m.includes('var reviewTargets=portraitFocus.map{[$0]} ?? targets')&&m.includes('if portraitFocus==nil,let chart=current.headChart')&&!m.includes('reviewPNGs=[imgs.0')&&u.includes('不发送修前对照图'),'optional review limited to new artwork');
 ok(manifest.includes('"ArtStudioPortrait.swift"')&&run.includes('NativeCharacterDetails,NativeFacialDetails')&&run.includes('ArtStudioAgent,ArtStudioPortrait,')&&sw.includes('reopened==result.full.master')&&ios.includes('testPortraitFinishRendersVisibleInnerPlanesAndRejectsOccludedInk'),'native and device coverage');
 ok(s.includes('if under.isEmpty {shell=old}')&&s.includes('apply(under+[first]+inkPaint)')&&s.includes('自由眉线、眼线或游丝'),'gesture-only no boilerplate eye');
 ok(s.includes('flat=NativeArtMaster.Mark(path:m.path')&&s.includes('levels[Int(a)/8]+=1')&&s.includes('used.count>=3,last-first>=3')&&m.includes('checkFalloff:study.feature == .glaze'),'actual visible gradient interior vs flat paint');
 return nOK
}
function portraitPixels(read){
 const tests=read('ArtStudioTests/Portrait.swift'),s=read('Animuse/App/ArtStudioPortrait.swift');
 const data=name=>JSON.parse(tests.match(new RegExp('let '+name+'=##"(\\{.*?\\})"##'))[1]);
 const eye=data('eye'),lip=data('lip'),hair=data('fiber').fiber;
 const [visibleMin,innerMin]=s.match(/visible>=(\d+),inner>=(\d+)/).slice(1).map(Number);
 const aCut=+s.match(/surface\[i\+3\]<(\d+)/)[1];
 let total=0;function ok(b,m){if(!b)throw Error(m);total++}
 const rgb=h=>[parseInt(h.slice(1,3),16),parseInt(h.slice(3,5),16),parseInt(h.slice(5,7),16),255];
 const clear=[0,0,0,0],skin=rgb('#C59888'),blend=(b,c,f)=>c.map((v,i)=>i===3?255:Math.round(b[i]*(1-f)+v*f));
 const W=134,H=83,X=500,Y=502,window=[8,3,124,77];
 function rgbDist(a,b){return Math.max(...a.map((v,j)=>Math.abs(v-b[j])))}
 function cubic(t,a,b){return 3*(1-t)**2*t*a+3*(1-t)*t*t*b+t*t*t}
 function field(x,c1,c2){let lo=0,hi=1;for(let i=0;i<24;i++){let t=(lo+hi)/2;if(cubic(t,c1[0],c2[0])<x)lo=t;else hi=t}let t=(lo+hi)/2;return 3*(1-t)**2*t*c1[1]+3*(1-t)*t*t*c2[1]}
 function chart(recipe){const G=recipe.guide,A=G[0],B=G[3],dx=B[0]-A[0],dy=B[1]-A[1],w=Math.hypot(dx,dy),ux=dx/w,uy=dy/w;
  const loc=([x,y])=>[((x-A[0])*ux+(y-A[1])*uy)/w,(-(x-A[0])*uy+(y-A[1])*ux)/w],Q=G.map(loc);
  return {w,loc,xy:(u,v)=>[A[0]+w*(ux*u-uy*v),A[1]+w*(uy*u+ux*v)],bounds:u=>[field(u,Q[1],Q[2]),field(u,Q[5],Q[4])]}
 }
 function layer(recipe,high=true,shell=false){const z=chart(recipe),c=recipe.palette.map(rgb),eye=recipe.iris,light=recipe.light;
  return (x,y)=>{const [u,v]=z.loc([x,y]);if(u<0||u>1)return clear;
   const [up,dn]=z.bounds(u);if(v<up||v>dn)return clear;
   if(shell||!high)return c[eye?1:2];
   if(eye){let [cx,depth,rr,pupil]=eye,[ct,cd]=z.bounds(cx),cy=ct+(cd-ct)*depth,R=Math.hypot(u-cx,v-cy),col=R<rr?c[0]:c[1];
    if(R<rr*.88)col=c[2];if(R<rr*pupil)col=c[0];
    if(v-up<(dn-up)*.17)col=blend(col,c[3],.49);
    if(Math.hypot(u-cx-light[0]*rr*.36,v-cy-light[1]*rr*.36)<rr*.15)col=c[4];return col;
   }
   const [l,r,gap]=recipe.parting,mix=u*u*(3-2*u),mid=up+(dn-up)*(l+(r-l)*mix),open=Math.min(mid-up,dn-mid)*gap*Math.sin(Math.PI*u);
   if(v<mid-open)return c[1];if(v<mid+open+.006)return c[0];
   return (u>.32&&u<.65&&Math.abs((v-mid)/(dn-mid)-.5)<.09)?blend(c[2],c[4],.68):c[2]
  }
 }
 function images(recipe,opt={}){const core=layer(recipe,true),shell=layer(recipe,false,true);let ims=[[],[],[],[],[]];
  for(let k=0;k<W*H;k++){const ix=k%W,iy=Math.floor(k/W),x=ix+X+.5,y=iy+Y+.5,mark=core(x,y),flat=shell(x,y),within=opt.hole?!(ix>=60&&ix<=66&&iy>=38&&iy<=46):true,
   fore=opt.cover||(opt.hideHole&&!within),base=within?skin:clear,top=fore?rgb('#141520'):null;
   const added=mark[3]?mark:clear,old=top||base,full=top||(mark[3]?mark:base),simple=top||(flat[3]?flat:base);
   [old,full,simple,base,added].forEach((v,j)=>ims[j].push(v))
  } return ims
 }
 function proof(ims){let [a,b,c,d,e]=ims,seen=0,inner=0;for(let k=0;k<W*H;k++){
  const x=k%W,y=Math.floor(k/W),delta=rgbDist(a[k],b[k]),ix=x>=window[0]&&x<window[2]&&y>=window[1]&&y<window[3];
  if(delta>1&&!ix)return 'window';if(e[k][3]>3&&d[k][3]<aCut)return 'surface';if(e[k][3]>3){if(delta>3)seen++;if(rgbDist(b[k],c[k])>3)inner++}
 }return seen>=visibleMin&&inner>=innerMin?'visible':'hidden'}
 const view=images(eye.face);ok(proof(view)==='visible','eye native-layer analogue');
 const mouth=images(lip.face);ok(proof(mouth)==='visible','two lip planes/parted contact');
 ok(proof(images(eye.face,{cover:true}))==='hidden','opaque foreground hiding all new ink');
 ok(proof(images(eye.face,{hole:true,hideHole:true}))==='surface','off-surface ink fails even behind foreground');
 ok(proof([view[0],view[1],view[1],view[3],view[4]])==='hidden','flat shell looks different but no internal contribution');
 let bad=view.map(im=>im.slice());bad[1][1]=rgb('#FFFFFF');ok(proof(bad)==='window','new stray mark outside focus');
 const z=chart(eye.face),c=eye.face.palette.map(rgb),cur=layer(eye.face),op=layer({...eye.face,light:[.8,.6]});
 const [cx,f,r]=eye.face.iris,[ut,dt]=z.bounds(cx),cy=ut+(dt-ut)*f,hit=z.xy(cx-.8*r*.36,cy-.6*r*.36);
 ok(rgbDist(cur(...hit),c[4])===0&&rgbDist(op(...hit),c[4])>10,'moving the lamp moves the glint');
 ok(cur(...z.xy(cx,ut-.02))[3]===0&&cur(...z.xy(cx,dt+.02))[3]===0,'iris stays occluded by lid');
 ok(rgbDist(cur(...z.xy(cx,cy)),c[0])===0,'authored pupil gets the focal dark');
 const z2=chart(lip.face),lc=layer(lip.face),[ut2,dt2]=z2.bounds(.5);
 ok(rgbDist(lc(...z2.xy(.5,ut2+(dt2-ut2)*.12)),rgb(lip.face.palette[1]))===0,'upper lip value');
 ok(rgbDist(lc(...z2.xy(.5,ut2+(dt2-ut2)*.9)),rgb(lip.face.palette[2]))===0,'lower lip value');
 ok(lip.face.parting[0]!==lip.face.parting[1]&&lc(...z2.xy(.5,dt2+.02))[3]===0,'asymmetric lip seam, no spill');
 // Sample the artist-authored cubic as a curved material coordinate (not the renderer).
 const G=hair.guide,pt=t=>[0,1].map(i=>(1-t)**3*G[0][i]+3*(1-t)**2*t*G[1][i]+3*(1-t)*t*t*G[2][i]+t**3*G[3][i]);
 const track=Array.from({length:81},(_,i)=>pt(i/80));let lengths=[0];for(let i=1;i<track.length;i++)lengths.push(lengths[i-1]+Math.hypot(...track[i].map((v,j)=>v-track[i-1][j])));
 const N=i=>{let x=track[i+1][0]-track[i-1][0],y=track[i+1][1]-track[i-1][1],w=Math.hypot(x,y);return [-y/w,x/w]};
 const strip=(i,side)=>{let n=N(i),t=lengths[i]/lengths.at(-1),w=t<.5?hair.widths[0]+2*t*(hair.widths[1]-hair.widths[0]):hair.widths[1]+2*(t-.5)*(hair.widths[2]-hair.widths[1]);return track[i].map((v,j)=>v+side*n[j]*w*.22)};
 for(let i of [12,30,50,68]){let n=N(i),l=strip(i,1),r=strip(i,-1);ok(l.reduce((s,v,j)=>s+(v-r[j])*n[j],0)>0,'side follows changing material normal');}
 ok(hair.widths[2]<hair.widths[1]&&lengths.at(-1)>Math.hypot(...G[3].map((v,j)=>v-G[0][j])),'taper along arc, not screen axes');
 // Continuous alpha across a face plane; exclude antialias-only edges and hidden gradients.
 function levels(sampler,seen=true){const bins=Array(32).fill(0),I=(x,y)=>sampler(Math.hypot(x-31,y-29));for(let y=2;y<59;y++)for(let x=2;x<61;x++){let a=I(x,y);if(seen&&a>3&&[I(x-2,y),I(x+2,y),I(x,y-2),I(x,y+2)].every(v=>v>3))bins[a>>3]++}const used=bins.map((v,i)=>v>=4?i:-1).filter(i=>i>=0);return used.length>=3&&used.at(-1)-used[0]>=3}
 const fade=r=>Math.round(102*Math.max(0,1-r/23));
 ok(levels(fade),'visible continuous interior of editable radial wash');
 ok(!levels(r=>r<=23?64:0),'opaque flat patch rejected');
 ok(!levels(r=>r<22?72:r<=23?Math.round(72*(23-r)):0),'antialias-only boundary cannot masquerade as internally graded');
 ok(!levels(fade,false),'occluded graded wash is not proven');
 const widths=[.1,.62,1,.12].map(v=>v*4);ok(widths[0]<widths[1]&&widths[3]<widths[2]&&Math.max(...widths)===4,'deliberate start, pressure and release without remaking a feature');
 return total
}
const read=p=>readFileSync(new URL("../"+p,import.meta.url),"utf8");
console.log("PASS",portraitWire(read),"entry/scope contracts;",portraitPixels(read),"independent software colour, curve, occlusion and focus checks; not iOS or artistic grading.");
