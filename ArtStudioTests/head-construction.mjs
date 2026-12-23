// node ArtStudioTests/head-construction.mjs. Independent software projection/raster and source routing. Not an iOS or human beauty test.
import {readFileSync} from "node:fs";
function headWire(read){
 const app=read('Animuse/App/AppModel+ArtStudio.swift'),agent=read('Animuse/App/ArtStudioAgent.swift'),head=read('Animuse/App/ArtStudioHead.swift'),pipeline=read('Animuse/App/ArtStudioPipeline.swift'),swift=read('ArtStudioTests/Head.swift'),ios=read('NativeTests/ArtStudioPreviewTests.swift'),pbx=read('Animuse.xcodeproj/project.pbxproj'),build=read('ArtStudioTests/run.sh');
 let n=0;function ok(v,m){if(!v)throw Error(m);n++}
 ok(app.includes('ArtStudio.FocalPlan.self,system+pairedDirection+"\\n"+ArtStudio.HeadChart.contract')&&app.includes('ArtStudio.OrdinaryHeadPlan.self')&&app.includes('else if kind == .actor,staged'),'both real actor entry points');
 ok(app.includes('HeadChart.decision(v.aim.head,v.aim.headOmission,v.plan)')&&app.includes('HeadChart.decision(v.head,v.headOmission,v.plan)')&&agent.includes('["tiny","hidden","nonhuman","outside","intentional"]'),'explicit unsupported subject, not silent universal face preset');
 ok(agent.includes('var h=automaticPortrait?.aim.head ?? standaloneHead')&&agent.includes('var standaloneHead:HeadChart?=nil'),'legacy compatibility and durable chart');
 ok(app.includes('if let h=current.headChart,h.part==part.id,intent==nil')&&app.includes('ask(ArtStudio.HeadDrawing.self,ArtStudio.HeadDrawing.contract,input+note,images)')&&app.includes('let block=try sheet.block(h,plan:current.plan)'),'first native head painted through compiler');
 ok(app.includes('worker.headEvidence(trial,trial.headChart ?? h)')&&pipeline.includes('head.part==part.id')&&pipeline.includes('?.marks.count==head.count')&&pipeline.includes('draft.refinementCursor=n+1;try gate();try checkpoint(draft)'),'check first actual face; skip duplicate generic layer passes and checkpoint');
 ok(agent.includes('u*cos(hTurn)+z*sin(hTurn)')&&agent.includes('sin(vTurn)')&&agent.includes('0.47*side*sin(hTurn)')&&agent.includes('x*cos(r)-y*sin(r)'),'shared depth, perspective compression, pitch and roll');
 ok(agent.includes('(yaw<62 || right == .hidden)')&&head.includes('if mode == .hidden {guard s==nil')&&head.includes('guard let line=s.closed,line.width != nil,s.open==nil'),'far and closed eye cannot invent pupils');
 ok(head.includes('cross(a,b,c)*cross(a,b,d)<0')&&head.includes('inside(h.axis($0.role).0)')&&head.includes('clip:marks[0].path'),'authored non-crossing skull supports projected features');
 ok(head.includes('Double(h.gazeX)*0.39')&&head.includes('let top=max(value(x,e.top),gy-span),bottom=min(value(x,e.bottom),gy+span)')&&head.includes('try disk(e.radius*e.pupil,e.colors[2])'),'one linked gaze and actual clipped iris/pupil vectors');
 ok(app.includes('shapes.removeSubrange(range)')&&app.includes('hits[b.role+"Pupil"]=try ArtStudio.headHit')&&app.includes('surface.layers[index].art=VectorArt(shapes:[art.shapes[0]])'),'real composition minus groups, actual pupil-only and skin plate');
 ok(head.includes('for v in [0.22,0.46,0.68,0.82]')&&head.includes('if !skin(h.axis(b.role).0)')&&app.includes('failed.insert(100)'),'jaw/crown and semantic surface coverage verified');
 ok(head.includes('pupils[0].u-pupils[1].u')&&head.includes('pupils[0].v-pupils[1].v')&&head.includes('local(r.x-l.x,r.y-l.y).x<0.50*expected')&&head.includes('local(m.x-n.x,m.y-n.y).y'),'gaze divergence, colliding eyes and mouth/nose order in rolled axes');
 ok(pipeline.includes('draft.headChart?.finding($0)')&&app.includes('current.headChart?.finding(index)')&&app.includes('failed.formUnion(try headEvidence(draft,head))'),'local failure enters existing repair and re-review loop');
 ok(app.includes('measured.editable.contains(h.bands[j].role)')&&app.includes('edit.moves.allSatisfy({measured.editable.contains($0.role)})')&&app.includes('type==ArtStudio.HeadAdjustment.self'),'no guessed correction to occluded features or text retry');
 ok(head.includes('Set(moves.map(\\.role)).count==moves.count')&&head.includes('m.role != "head"')&&head.includes('for i in Array(slot.range)+relief')&&head.includes('width:ink.width,opacity:ink.opacity,gradient:ink.gradient')&&head.includes('pathPressure:ink.pathPressure')&&head.includes('clip:block.clip,pivot:block.pivot,anchors:block.anchors'),'feature family geometry moves as one; identity and ink preserved');
 ok(head.includes('for v in [Vec2(x,y),p]')&&app.includes('worker.protectFace(current,next,h,moving:')&&app.includes('!moving.contains($0.role)')&&app.includes('a[j+$0]==b[j+$0]')&&pipeline.includes('sculptor(draft,focus,note+')&&pipeline.includes('faults.isSubset(of:$0)'),'old/new controls, full pixels, exact correction window and monotonic recheck');
 ok(app.includes('charged.headRepairSpent=true;charged.needsVisualPass=true;try gate();try file.write(charged)')&&app.includes('command == .resume,draft.headRepairSpent==true')&&app.indexOf('try file.write(charged)')<app.indexOf('ask(ArtStudio.HeadAdjustment.self'),'standalone repair charged durably before request');
 ok(app.includes('if !visualAllowed,let head=current.headChart')&&app.includes('纯文字入口不发送图片或追加修稿')&&app.includes('images.count <= (duringStudy ? 2:3)'),'no extra picture, no paid fallback for ordinary text-only');
 ok(agent.includes('q.part==aim.head?.part,q.feature != "glaze"')&&app.includes('try measurement(trial.full).0.isEmpty'),'do not cover an approved eye with a second cosmetic eye');
 ok(swift.includes('try await A.run(d,visual:false')&&ios.includes('worker.inspectHead(d,ch)')&&build.includes('ArtStudioHead')&&pbx.includes('path = "ArtStudioHead.swift"'),'target, pipeline and native diagnostics wired');
 return n
}
function headPixels(){
 let n=0;const ok=(v,m)=>{if(!v)throw Error(m);n++},deg=Math.PI/180,W=208,H=192;
 function rig(yaw=28,roll=12,pitch=10){const y=yaw*deg,r=roll*deg,p=pitch*deg,width=112,height=132;
  let rot=(x,z)=>[104+x*Math.cos(r)-z*Math.sin(r),94+x*Math.sin(r)+z*Math.cos(r)];
  let anchor=(u,v,z)=>rot(width*.5*(u*Math.cos(y)+z*Math.sin(y)),height*(v-.5)*Math.cos(p)-height*.24*z*Math.sin(p));
  function eye(s){const cen=anchor(s*.43,.43,.61),w=width*.24*Math.max(.31,Math.cos(y)-.47*s*Math.sin(y));return {cen,w,h:height*.13}}
  let inverse=(dx,dy)=>[dx*Math.cos(r)+dy*Math.sin(r),-dx*Math.sin(r)+dy*Math.cos(r)];
  return {rot,anchor,eye,inverse,yaw,roll,width,height}}
 let front=rig(0),turn=rig(),mirror=rig(-28),tilt=rig(28,-27),down=rig(28,0,24);
 ok(front.eye(-1).w===front.eye(1).w,'front centres without forcing identical curves');
 ok(turn.eye(1).w<turn.eye(-1).w&&mirror.eye(-1).w<mirror.eye(1).w,'foreshortening switches with the head');
 ok(down.anchor(0,.61,.83)[1]!==rig(28,0,0).anchor(0,.61,.83)[1],'pitch moves nose relative to facial plane');
 let face=(x,y)=>((x-104)/54)**2+((y-94)/66)**2<1;
 function draw(R,{without='',hidden=false,profile=false,wink=false,wrong=false,moveMouth=false}={}){
  let out=new Uint8Array(W*H),sets=new Map();function add(id,j,col){if(id===without||((id.endsWith('Pupil')||id.endsWith('Iris'))&&without===id.replace(/(Pupil|Iris)$/,'Eye')))return;out[j]=col;let set=sets.get(id)||new Set();set.add(j);sets.set(id,set)}
  for(let y=0;y<H;y++)for(let x=0;x<W;x++){const j=y*W+x;if(!face(x,y))continue;add('head',j,160);
   for(const [s,name] of [[-1,'l'],[1,'r']]){if(profile&&s===1)continue;const e=R.eye(s),[a,b]=R.inverse(x-e.cen[0],y-e.cen[1]),u=a/e.w+.5,v=b/e.h+.5;
    const cut=Math.max(0,4*u*(1-u)),upper=.48-(s===-1?.33:.26)*cut,lower=.49+(s===-1?.25:.32)*cut;
    if(u>=0&&u<=1){let by=.48-0.80+.13*(u-.4)**2;
      if(Math.abs(v-by)<.07)add(name+'Brow',j,47);
      if(wink&&s===-1){if(Math.abs(v-(.52+.07*cut))<.07)add(name+'Eye',j,39);continue}
      if(v>=upper&&v<=lower){let gx=wrong&&s===1?.12:.62,gY=.50,rad=((u-gx)*e.w)**2+((v-gY)*e.h)**2;
       add(name+'Eye',j,213);if(rad<(e.w*.19)**2)add(name+'Iris',j,101);if(rad<(e.w*.105)**2)add(name+'Pupil',j,29)}
    }}
   const nose=R.anchor(0,.554,.83),mouth=R.anchor(0,moveMouth?.44:.76,.62),[nx,ny]=R.inverse(x-nose[0],y-nose[1]),[mx,my]=R.inverse(x-mouth[0],y-mouth[1]);
   if(Math.abs(nx-ny*.17)<1.5&&Math.abs(ny)<8)add('nose',j,89);
   if((mx/15)**2+(my/3.6)**2<1)add('mouth',j,78);
   let e=R.eye(1);if(hidden&&Math.abs(x-e.cen[0])<e.w*.72&&Math.abs(y-e.cen[1])<e.h*.65)out[j]=29
  }return {out,sets}}
 function hit(a,b){let n=0,x=0,y=0;for(let i=0;i<a.length;i++)if(Math.abs(a[i]-b[i])>4){n++;x+=i%W;y+=Math.floor(i/W)}return n>=3?{n,x:x/n,y:y/n}:null}
 function observe(R,opt,id){return hit(draw(R,opt).out,draw(R,{...opt,without:id}).out)}
 const image=draw(turn);for(const name of ['l','r']){
  let aperture=image.sets.get(name+'Eye'),iris=image.sets.get(name+'Iris'),pupil=image.sets.get(name+'Pupil');
  ok([...iris].every(i=>aperture.has(i))&&[...pupil].every(i=>iris.has(i)),'real coloured disks clipped to eyelid');
  ok(observe(turn,{},name+'Pupil')?.n>=3,'contrast belongs to this pupil rather than similarly coloured outside ink')}
 ok(!draw(turn,{profile:true}).sets.has('rEye')&&!draw(turn,{profile:true}).sets.has('rPupil'),'no hidden eye in side-on view');
 ok(!draw(turn,{wink:true}).sets.has('lPupil')&&draw(turn,{wink:true}).sets.has('lEye'),'closed eyelid still readable, no iris');
 ok(observe(turn,{hidden:true},'rPupil')===null,'same-colour foreground hair covering a pupil is not eye evidence');
 function disparity(R,o){let us=[];for(const [s,k]of [[-1,'l'],[1,'r']]){let p=observe(R,o,k+'Pupil');if(!p)return Infinity;const e=R.eye(s);us.push(R.inverse(p.x-e.cen[0],p.y-e.cen[1])[0]/e.w)}return Math.abs(us[0]-us[1])}
 ok(disparity(turn,{})<.24&&disparity(tilt,{})<.24,'shared gaze on rolled/slanted eyes');
 ok(disparity(turn,{wrong:true})>.24,'misdirected second pupil rejected');
 function order(R,o){let m=observe(R,o,'mouth'),z=observe(R,o,'nose');return R.inverse(m.x-z.x,m.y-z.y)[1]}
 ok(order(tilt,{})>5&&order(tilt,{moveMouth:true})<0,'nose/mouth order checked along local head axis');
 function intersects(a,b,c,d){const f=(x,y,z)=>(y[0]-x[0])*(z[1]-x[1])-(y[1]-x[1])*(z[0]-x[0]);return f(a,b,c)*f(a,b,d)<0&&f(c,d,a)*f(c,d,b)<0}
 ok(intersects([0,0],[90,80],[5,85],[94,0])&&!intersects([0,0],[80,0],[50,50],[5,80]),'bow-tie outline vs ordinary jaw edge');
 const roles={head:[[4,16],[62,3],[93,51],[54,99]],leftEye:[[24,40],[31,35],[40,41],[32,46]],pupil:[[29,38],[33,40],[30,42]],mouth:[[34,73],[48,70],[65,76]],other:[[17,110],[80,133]]};
 let old=JSON.stringify(roles);function move(names,dx,dy){const z=JSON.parse(old);for(const name of names){if(['head','other'].includes(name)||Math.abs(dx)>8||Math.abs(dy)>8)return null;z[name]=z[name].map(([x,y])=>[x+dx,y+dy]);if(z[name].some(([x,y])=>x<0||x>100||y<0||y>100))return null}return z}
 let edit=move(['leftEye','pupil','mouth'],3,-1);ok(edit&&JSON.stringify(edit.head)===JSON.stringify(roles.head)&&JSON.stringify(edit.other)===JSON.stringify(roles.other)&&JSON.stringify(roles)===old,'head/other parts and source unchanged');
 ok(edit.pupil[0][0]-edit.leftEye[0][0]===roles.pupil[0][0]-roles.leftEye[0][0],'linked ocular geometry keeps relative position');
 ok(!move(['head'],2,0)&&!move(['leftEye'],12,0),'no silhouette or oversized unproved repair');
 const budget=(grant,used,proven)=>grant&&!used&&proven?['persist','text','recheck']:[];
 for(const args of [[false,false,true],[true,true,true],[true,false,false]])ok(budget(...args).length===0,'no image/repair replay on missing consent, charged restart or missing evidence');
 ok(budget(true,false,true).join()==='persist,text,recheck','bounded normal adjudication sequence');
 return n
}
const read=p=>readFileSync(new URL("../"+p,import.meta.url),"utf8");
console.log("PASS",headWire(read),"head routing/geometry contracts and",headPixels(),"independent software raster/pose/rollback counterexamples; not real facial quality QA");
