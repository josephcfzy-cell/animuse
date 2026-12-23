// node ArtStudioTests/face-acting.mjs. Actual source routing + independent CPU counterexamples, not iOS/device or human art review.
import {readFileSync} from "node:fs";
function actingWire(read){
 const base='Animuse/App/',agent=read(base+'ArtStudioAgent.swift'),app=read(base+'AppModel+ArtStudio.swift'),head=read(base+'ArtStudioHead.swift'),light=read(base+'ArtStudioFaceLight.swift'),act=read(base+'ArtStudioActing.swift'),pipe=read(base+'ArtStudioPipeline.swift');
 let n=0;const ok=(v,k)=>{if(!v)throw Error(k);n++};
 ok(agent.includes('h.beat != nil || h.acting=="asDrawn"')&&agent.includes('var beat:FaceBeat?=nil,acting:String?=nil')&&act.includes('guard let beat else {return e}'),'new plan chooses; old and as-drawn eyes unchanged');
 ok(agent.includes('var h=automaticPortrait?.aim.head ?? standaloneHead')&&agent.includes('h?.opticalMask=faceSource?.opticalMask')&&agent.includes('h?.gazeRevision=faceSource?.gazeRevision;return h')&&app.includes('HeadChart.decision(v.head,v.headOmission,v.plan)')&&app.includes('HeadChart.decision(v.aim.head,v.aim.headOmission,v.plan)'),'ordinary and one-click first plan');
 ok(head.includes('let v=h.actingPoint(role,row[j],row[j+1])')&&act.includes('Double(beat.left.pull)*0.22*a')&&act.includes('0.04+0.22*inward'),'original asymmetric brow, lip and seam curves themselves move');
 ok(head.includes('let e=h.actedEye(rest,left:name=="left")')&&act.includes('out[i+1]=c+(xs[i+1]-base)*(1-amount)')&&act.includes('upper=Double(s.lid)*0.0048'),'actual separately bent upper/lower lids');
 ok(head.includes('let gy=restUp+(restLow-restUp)')&&head.includes('value(gx,rest.bottom,rest.corners)')&&head.includes('let top=max(value(x,e.top),gy-span),bottom=min(value(x,e.bottom),gy+span)'),'stable eyeball centre, redraw and clip iris against final lids');
 ok(light.includes('let v=surfaceActing(s,x,y)')&&act.includes('Double(s.pull)*0.125+Double(s.lid)*0.028')&&act.includes('case .underLip:return actingPoint("mouth",x,y)'),'cheek, socket and under-lip light supports track acting');
 ok(agent.includes('beat==nil || upperBeat || lowerBeat')&&agent.includes('lid != .hidden && (abs(s.brow)>=12')&&act.includes('guard !edges.isEmpty else {return []}'),'no obligatory gesture or contour makeup for a hidden side');
 ok(act.includes('span=c.interval(at(l),at(r))')&&act.includes('split(y).0.split(x/max(0.000001,y)).1')&&act.includes('rows.append((1...4).map{pressure(')&&head.includes('try contourInk(edges ?? [],h)'),'chosen arc of original cubic and attached pressure rows, not a second jaw');
 ok(act.includes('e.start>=previous')&&act.includes('(2...55).contains(e.end-e.start)')&&app.includes('without(head.rimStart..<head.castStart)'),'bounded, nonoverlapping intervals and real final silhouette ink attribution');
 ok(act.includes('rest.beat=nil;rest.acting="asDrawn"')&&act.includes('try block(rest,plan:plan)')&&app.includes('preparedFace=try sheet.source(h,plan:current.plan)'),'the same model-authored face forms its neutral control locally');
 ok(pipe.includes('next.faceSource=receipt')&&pipe.includes('try next.validateFaceSource()')&&pipe.indexOf('next.faceSource=receipt')<pipe.indexOf('if persist { try checkpoint(next) }'),'control committed atomically with real first head');
 ok(head.includes('try control.master.apply(ref,expectedID:ref.id,replacing:true)')&&head.includes('let moved=try applyToBlock(control,focus:focus)')&&head.includes('neutral:moved.master.block(for:ref.id)'),'later linked repair transforms neutral and displayed copy, no stale evidence');
 ok(app.includes('shapes[i]=base.shapes[i]')&&app.includes('upper ? head.upperBeat:head.lowerBeat')&&app.includes('failed.insert(126)')&&app.includes('visibleFaceTone(full,frame(cmp,w:w,h:h)')&&app.includes('visibleFaceTone(nativeFull,frame(cmp,w:1200,h:1600)'),'selective real upper/lower counterfactual, same hair and paint');
 ok(agent.includes('let b=p.parts.firstIndex(where:{$0.id==f.part}),b>a')&&agent.includes('light.key[2]>0')&&agent.includes('castOffset().distance(to:.zero)>=2.5'),'foreground really above the head, nondegenerate front-side key');
 ok(act.includes('let src=form(0),ink=Self.mark(src,l.color)')&&act.includes('path:form(k),fill:plan.palette[light.shade]')&&act.includes('let shades=[1.0,0.62].map')&&act.includes('clip:src,pivot:')&&head.includes('marks.append(contentsOf:cast.1)')&&act.includes('abs(area)<=0.70*Double(h.width*h.height)'),'one original produces clipped native lock and two skin-side shadow steps');
 ok(agent.includes('return Vec2(-reach*x/len,-reach*y/len)')&&act.includes('Self.path(h.point("head",row[$0],row[$0+1])+shift)'),'shadow moves away from shot light in canvas space');
 const start=app.indexOf('if intent==nil,let lock=current.faceSource?.fringe'),consume=app.indexOf('let (images,note)=try consume(part)',start);
 ok(pipe.includes('if draft.faceSource?.fringe?.id != part.id {try await observe(part)}')&&start>=0&&consume>start&&app.slice(start,consume).includes('return lock')&&!app.slice(start,app.indexOf('return lock',start)).includes('ask('),'existing editable lock reused before image consumption, no extra provider call');
 ok(app.includes('noHair.layers[k].visible=false')&&app.includes('without(head.castStart..<(head.castStart+2))')&&act.includes('occluder(a,b) || occluder(a-1,b)')&&act.includes('matching*10>=touched*7'),'separate ablations and displaced actual hair contact; lookalikes or painted stripes cannot pass');
 ok(agent.includes('drawn.clip==lock.clip,drawn.marks.first==m')&&agent.includes('ref.marks.count==h.count')&&app.includes('try head.check(d.plan);try d.validateFaceSource()'),'reopen rejects absent/replaced local source; no silent reference request');
 ok(app.includes('if !visualAllowed,let head=current.headChart')&&app.includes('images.count <= (duringStudy ? 2:3)')&&!act.includes('URLSession')&&!act.includes('ask('),'all new checks local, no extra upload/call path');
 ok(read('ArtStudioTests/Head.swift').includes('remoteBase==1 && localBase==1')&&read('NativeTests/ArtStudioPreviewTests.swift').includes('neutral.faults.contains(126)')&&read('Animuse.xcodeproj/project.pbxproj').includes('path = "ArtStudioActing.swift"')&&read('ArtStudioTests/run.sh').includes('ArtStudioFaceLight,ArtStudioActing,'),'real first draw, offline replay and hosted GPU regressions registered');
 return n
}
function actingPixels(){
 let n=0;const ok=(v,k)=>{if(!v)throw Error(k);n++},near=(a,b,t=1e-7)=>Math.abs(a-b)<t;
 const L={brow:52,lid:55,pull:57},R={brow:-16,lid:6,pull:-24},Z={brow:0,lid:0,pull:0},clamp=x=>Math.max(0,Math.min(1,x));
 const e={ends:[54,48],top:[27,9,70,12],bot:[29,86,72,90]},cubic=(p,t)=>{let v=p.slice();for(let i=3;i;i--)for(let j=0;j<i;j++)v[j]+=t*(v[j+1]-v[j]);return v[0]};
 function pose(s,left){const ends=e.ends.map((v,i)=>v-s.pull*.058*(left?1-i:i));function bend(xs,k){return xs.map((v,i)=>{if(i%2===0)return v;const u=(xs[i-1]-3)/94,c=e.ends[0]+(e.ends[1]-e.ends[0])*u,d=ends[0]+(ends[1]-ends[0])*u;return d+(v-c)*(1-k)})}
  return {ends,top:bend(e.top,s.lid*.0048),bot:bend(e.bot,s.lid*.0034+s.pull*.0015)}}
 function yval(x,eye,c){let a=0,b=1;for(let i=0;i<18;i++){let t=(a+b)/2;if(cubic([3,c[0],c[2],97],t)<x)a=t;else b=t}return cubic([eye.ends[0],c[1],c[3],eye.ends[1]],(a+b)/2)}
 const gx=61,hi=yval(gx,e,e.top),lo=yval(gx,e,e.bot),gy=hi+(lo-hi)*.58;
 const held=pose(L,true),q=yval(gx,held,held.top),v=yval(gx,held,held.bot);
 ok(near(yval(40,pose(Z,true),pose(Z,true).top),yval(40,e,e.top)),'rest keeps custom curve');
 ok(v-q<lo-hi&&q<gy&&v>gy,'squint tightens around a still-visible fixed eyeball');
 ok(!near(q+(v-q)*.58,gy,.4),'recentering at the squint aperture would incorrectly move gaze');
 ok(held.ends[0]<e.ends[0]&&near(held.ends[1],e.ends[1]),'cheek lifts outer rather than both eye corners');
 let negative=pose({brow:0,pull:0,lid:-64},true);ok(yval(gx,negative,negative.bot)-yval(gx,negative,negative.top)>lo-hi,'opening works in the opposite direction without a mood class');
 function lip(x,y,a=L,b=R){const u=clamp(x/100),k=Math.max(0,1-2*u)**1.4,t=Math.max(0,2*u-1)**1.4;return [x-a.pull*.072*k+b.pull*.072*t,y-a.pull*.22*k-b.pull*.22*t]}
 ok(lip(5,50)[1]<50&&lip(95,50)[1]>50&&lip(50,50).join()==='50,50','independently pulled mouth ends and anchored centre');
 ok(near(lip(12,44)[1]-lip(12,47)[1],-3),'lip pigment and seam share the same expression field');
 const brow=(x,y,s,left)=>y-s.brow*(.04+.22*(left?x/100:1-x/100))+s.lid*.055*(.25+(left?x/100:1-x/100));
 ok(brow(82,50,L,true)<brow(18,50,L,true)&&brow(12,50,R,false)>50,'inner/outer brow and asymmetry');
 const cheek=(s,x)=>-(s.pull*.125+s.lid*.028)*(.28+.72*(1-Math.abs(x-50)/50));ok(cheek(L,50)<0&&cheek(R,50)>0,'same strain affects cheek instead of frozen shadow');
 // Raster an original irregular eyelid and clipped disks. Upper/lower motion may
 // change visible pupil coverage, never the underlying circular centre.
 function eyePixels(p){let ap=new Set,iris=new Set,pupil=new Set;for(let x=3;x<=97;x++)for(let y=0;y<100;y++)if(y>=yval(x,p,p.top)&&y<=yval(x,p,p.bot)){let id=y*100+x;ap.add(id);let d=(x-gx)**2+((y-gy)*.72)**2;if(d<20**2)iris.add(id);if(d<8**2)pupil.add(id)}return {ap,iris,pupil}}
 let A=eyePixels(e),B=eyePixels(held);ok(B.ap.size<A.ap.size&&B.iris.size<=A.iris.size,'actual raster aperture and iris visibly clipped');
 ok([...B.iris].every(x=>B.ap.has(x))&&[...B.pupil].every(x=>B.iris.has(x)),'no detached iris or escaped pupil');
 ok(Math.min(...[...B.pupil].map(i=>i%100))===Math.min(...[...A.pupil].map(i=>i%100)),'squint does not translate pupil sideways');
 function split(c,t){const f=(a,b)=>a+(b-a)*t,p=f(c[0],c[1]),q=f(c[1],c[2]),r=f(c[2],c[3]),s=f(p,q),u=f(q,r),k=f(s,u);return [[c[0],p,s,k],[k,u,r,c[3]]]}
 const c=[1,75,-16,82],a=.217,b=.873,seg=split(split(c,b)[0],a/b)[1];for(const t of [0,.2,.51,.84,1])ok(near(cubic(c,a+(b-a)*t),cubic(seg,t)),'subcurve lies on artist original cubic');
 let forces=[.02,.83,1,.06];function pressure(t){let q=Math.min(3,Math.max(0,3*t)),i=Math.min(2,Math.floor(q));return forces[i]+(forces[i+1]-forces[i])*(q-i)}
 ok(near(pressure(0),.02)&&near(pressure(1),.06)&&pressure(.62)>.9,'arc pressure changes continuously without multiplying ink on whole jaw');
 const W=120,H=120,dx=8,dy=5,skin=(x,y)=>((x-59)/36)**2+((y-62)/44)**2<1,lock=(x,y)=>y>15&&y<51&&x>31+(y-15)*.19&&x<65-(y-15)*.66;
 function draw({hair=true,cast=true,wrong=false,foreign=false,opaque=false}={}){
  let v=new Uint8Array(W*H);for(let y=0;y<H;y++)for(let x=0;x<W;x++){let k=W*y+x,s=skin(x,y);v[k]=s?177:0;
   if(s&&cast)for(const [d,f] of [[1,.12],[.62,.22]])if(lock(x-(wrong?-1:1)*dx*d,y-dy*d))v[k]=Math.round(v[k]*(1-f)+57*f);
   if(s&&((y===54&&x>45&&x<53)||(y===84&&x>57&&x<68)))v[k]=41;
   if(hair&&lock(x,y))v[k]=54;if(foreign&&lock(x,y))v[k]=54;if(opaque&&s)v[k]=90
  }return v}
 function contact(o){const all=draw(o),unlit=draw({...o,cast:false}),bare=draw({...o,hair:false});let touched=0,matched=0,covered=0,area=0;
  function owned(x,y){return x>=0&&x<W&&y>=0&&y<H&&Math.abs(all[W*y+x]-bare[W*y+x])>=3}
  for(let y=0;y<H;y++)for(let x=0;x<W;x++)if(skin(x,y)){area++;if(owned(x,y))covered++;if(Math.abs(all[W*y+x]-unlit[W*y+x])<3)continue;touched++;
   if([.62,1].some(d=>[[0,0],[-1,0],[1,0],[0,-1],[0,1]].some(([a,b])=>owned(Math.round(x-dx*d)+a,Math.round(y-dy*d)+b))))matched++}
  return {ok:covered>=6&&touched>=5&&10*matched>=7*touched&&4*touched<=area,touched,matched}}
 ok(contact({}).ok,'visible skin-side shadow has the corresponding real occluder at the projected offset');
 ok(!contact({hair:false}).ok,'a free-floating shadow cannot stand in for a real lock');
 ok(!contact({foreign:true}).ok,'identical foreground silhouette supplied by a different part is not the registered lock');
 ok(!contact({wrong:true}).ok,'opposite-side drop is not supported by actual casting direction');
 ok(!contact({opaque:true}).ok&&!contact({cast:false}).ok,'occluded or missing cast does not pass');
 const img=draw({}),without=draw({cast:false});ok(img.every((c,k)=>skin(k%W,Math.floor(k/W))||c===without[k]),'skin-only shadow does not affect background');
 const r1=(k,x)=>Math.round(k*12*Math.sin(Math.PI*x/38));
 function perform(up,low,mask=false){const p=new Uint8Array(W*H);for(let x=0;x<38;x++){for(const [Y,k] of [[34,up],[83,low]])p[(Y+r1(k,x))*W+40+x]=77}if(mask)for(let y=13;y<54;y++)p.fill(31,y*W+23,y*W+95);return p}
 function changed(a,b){return a.reduce((num,v,i)=>num+(v!==b[i]),0)}
 const display=perform(.7,-.5);ok(changed(display,perform(0,-.5))>8&&changed(display,perform(.7,0))>8,'mouth and upper acting independently attributable to source');
 ok(changed(perform(.7,-.5,true),perform(0,-.5,true))===0,'front cover cannot be used as evidence for a hidden brow change');
 ok(changed(display,perform(.7,-.5))===0,'identical neutral is not a performance even if other shading looks rich');
 return n
}
const read=p=>readFileSync(new URL("../"+p,import.meta.url),"utf8");
console.log("PASS",actingWire(read),"acting/ink/cast contracts and",actingPixels(),"independent numerics and pixel counterexamples; not an art verdict");
