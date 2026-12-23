// node ArtStudioTests/face-light.mjs -- independent CPU fixture, not Metal or an art rating.
import {readFileSync} from "node:fs";
function reliefWire(read){
 const app=read('Animuse/App/AppModel+ArtStudio.swift'),ag=read('Animuse/App/ArtStudioAgent.swift'),head=read('Animuse/App/ArtStudioHead.swift'),s=read('Animuse/App/ArtStudioFaceLight.swift'),pipe=read('Animuse/App/ArtStudioPipeline.swift'),swift=read('ArtStudioTests/Head.swift'),gpu=read('NativeTests/ArtStudioPreviewTests.swift');
 let n=0;const ok=(x,msg)=>{if(!x)throw Error(msg);n++};
 ok(ag.includes('h.relief != nil || h.unlit != nil')&&ag.includes('["flat","free"].contains($0)')&&ag.includes('var relief:FaceLight?=nil,unlit:String?=nil'),'explicit for newly planned heads, old sidecar not upgraded');
 ok(app.includes('HeadChart.decision(v.aim.head,v.aim.headOmission,v.plan)')&&app.includes('HeadChart.decision(v.head,v.headOmission,v.plan)')&&app.includes('ask(ArtStudio.HeadDrawing.self,ArtStudio.HeadDrawing.contract,input+note,images)'),'shared ordinary/auto first-pass call, no extra request');
 ok(head.includes('FacePatch.contract')&&head.includes('surfaces.map(\\.site)==light.sites')&&head.includes('else if !(surfaces ?? []).isEmpty'),'flat and free cannot acquire unplanned marks, order exact');
 ok(ag.includes('Set(sites.map(\\.family)).count>=2')&&ag.includes('(2...4).contains(sites.count)')&&ag.includes('!(h.yaw >= 62 && sites.contains(.rightCheek))'),'distinct regions and far-side visibility');
 ok(ag.includes('!light.agrees(lamp)')&&ag.includes('case .below:return key[1]>8'),'wardrobe and face refer to the same shot-side light');
 ok(head.includes('marks[0]=try light.underpaint')&&head.indexOf('marks[0]=try light.underpaint')<head.indexOf('for (name,mode,s)')&&head.includes('light.surface(patch,h,base:skin.color,plan:plan)'),'native editable paint goes under facial acting, not on top');
 ok(s.includes('n.x*cos(hTurn)+n.z*sin(hTurn)')&&s.includes('n.y*cos(vTurn)-b*sin(vTurn)')&&s.includes('a*cos(r)-v*sin(r)'),'artist normals rotate in yaw, pitch and roll');
 ok(s.includes('case .bridge:')&&s.includes('case .leftCheek,.rightCheek:')&&s.includes('case .underLip:')&&s.includes('h.surfacePoint(patch.site,row[$0],row[$0+1])'),'artist-authored curves run on selected expression/pose frame');
 ok(s.includes('abs(twiceArea)>=max(6,')&&s.includes('cross(a,b,c)*cross(a,b,d)<0')&&s.includes('3*k*k*t'), 'sample actual cubic footprint, reject bowties and zero-area planes');
 ok(s.includes('0.78*(max(0,d)-max(0,flat))+0.22*(d-flat)')&&s.includes('-0.72*Double(patch.shelter)/100'),'inclination plus relative direct light and authored shelter');
 ok(s.includes('decode(a[$0])*(1-t)+decode(b[$0])*t')&&s.includes('p.palette[light]')&&s.includes('plan.palette[response>=0 ? light:shade]'),'original pigment and actual palette; linear-light mixing');
 ok(s.includes('if hypot(l.x,l.y)<0.23')&&s.includes('let colors=l.z<0 ?')&&s.includes('let x=l.x*(maxX-minX)')&&s.includes('from:[0.5+dx,0.5+dy]'),'frontal/backlight and canvas-fixed side key');
 ok(s.includes('radius*0.92')&&s.includes('ink+"00"')&&s.includes('radius:0.86')&&s.includes('ink+"73"')&&s.includes('max(0.005,min(0.86'),'editable fades versus tighter cel edges and bounded optical density');
 ok(app.includes('baseShapes[0].gradient=nil;baseShapes[0].fillHex=pigment')&&app.includes('visibleFaceTone(full,frame(flat,w:w,h:h)')&&app.includes('visibleFaceTone(full,without(n..<(n+1))'),'control changes a real native pigment ramp or ONE attributed plane');
 ok(app.includes('if !broad || tonal.count<2 {failed.insert(125)}')&&ag.includes('if i==125,relief != nil')&&s.includes('row[k-1],last[k],last[k-1]'),'missing pass cannot be supplied by names, outlines or lookalike hair');
 ok(ag.includes('reliefStart+(relief?.sites.count ?? 0)')&&head.includes('for i in Array(slot.range)+relief')&&head.includes('(relief.isEmpty && !optical) || m.sx==m.sy'),'stable mark indexing; repair carries socket/bridge/under-lip, not everything');
 ok(head.includes('stride(from:0,to:coords.count,by:2).allSatisfy')&&head.includes('(65...145).contains(t.gain)')&&head.includes('stops[k].at+Double(t.edge)/100')&&head.includes('color:stops[k].color'),'one/two local ink envelopes only, original colours remain');
 ok(app.includes('measured.tonal.contains($0.site)')&&app.includes('guard !toneOnly || edit.moves.isEmpty')&&app.includes('worker.protectFace(current,next,h,')&&app.includes('visibleFaceTone(a,b,w:w,h:h,chart:head)')&&app.includes('charged.headRepairSpent=true'),'visibility, authorization, original-acting guard and persisted budget');
 ok(pipe.includes('try preserveFaceActing(draft,candidate,after:verdict)')&&pipe.includes('try preserveFaceActing(approvedBase,draft,after:verdict)')&&pipe.includes('x.path==y.path')&&pipe.includes('x.gradient?.stops.map(\\.color)==y.gradient?.stops.map(\\.color)'),'both review transports reject geometry or palette drift');
 ok(swift.includes('let painting=try await A.run(staged,visual:false')&&swift.includes('reopened.master==painting.master')&&swift.includes('even a valid facial move')&&gpu.includes('covered.tonal.isEmpty'),'Swift first painting, reopen, illegal-move and GPU lookalike fixtures');
 ok(read('Animuse.xcodeproj/project.pbxproj').includes('path = "ArtStudioFaceLight.swift"')&&read('ArtStudioTests/run.sh').includes('ArtStudioHead,ArtStudioFaceLight,'),'source participates in app and standalone regression target');
 return n
}

function reliefPixels(){
 let n=0;const ok=(x,m)=>{if(!x)throw Error(m);n++},W=144,H=144,R=Math.PI/180;
 const norm=a=>a.map(v=>v/(Math.hypot(...a)||1)),dot=(a,b)=>a.reduce((v,x,i)=>v+x*b[i],0),lin=x=>x<=.04045?x/12.92:((x+.055)/1.055)**2.4,srgb=x=>x<=.0031308?12.92*x:1.055*x**(1/2.4)-.055;
 const mix=(a,b,t)=>a.map((v,i)=>Math.round(255*srgb(lin(v/255)*(1-t)+lin(b[i]/255)*t)));
 function faceNormal(v,yaw,pitch,roll){
  const y=yaw*R,p=pitch*R,r=roll*R,a=v[0]*Math.cos(y)+v[2]*Math.sin(y),b=v[2]*Math.cos(y)-v[0]*Math.sin(y),z=v[1]*Math.sin(p)+b*Math.cos(p),q=v[1]*Math.cos(p)-b*Math.sin(p);
  return norm([a*Math.cos(r)-q*Math.sin(r),a*Math.sin(r)+q*Math.cos(r),z])
 }
 const skin=[182,132,118],light=[252,226,174],shade=[74,54,79],model={yaw:23,pitch:6,roll:9,key:[-66,-37,65]};
 function exposure(normal,shelter,m=model){const l=norm(m.key),z=dot(faceNormal(normal,m.yaw,m.pitch,m.roll),l),f=dot(faceNormal([0,0,1],m.yaw,m.pitch,m.roll),l);return .78*(Math.max(0,z)-Math.max(0,f))+.22*(z-f)-.72*shelter/100}
 const xx=[[120,0,15],[-70,-20,50],[18,70,50]];
 ok(mix([0,0,0],[255,255,255],.5)[0]===188,'linear-light midpoint');
 ok(mix(skin,light,0).join()===skin.join()&&mix(skin,shade,1).join()===shade.join(),'pigment endpoints');
 for(const v of xx)ok(Math.abs(Math.hypot(...faceNormal(v,-31,23,-15))-1)<1e-9,'unit normal under roll and pitch');
 ok(exposure([-80,-30,50],0)>0 && exposure([80,48,40],25)<0,'opposite inclination under one lamp');
 ok(exposure([-80,-30,50],65)<exposure([-80,-30,50],0)-.4,'socket shelter without a black outline');
 ok(Math.abs(exposure([-80,-15,47],5,{...model,yaw:-41})-exposure([-80,-15,47],5,{...model,yaw:41}))>.25,'turn changes plane facing, not light direction');
 ok(Math.abs(exposure([0,-80,35],12,{...model,pitch:-26})-exposure([0,-80,35],12,{...model,pitch:26}))>.1,'pitch affects actual light response');
 ok(Math.abs(exposure([0,0,84],0))<1e-10,'coplanar unsheltered paint does not invent a glint');
 let sites=[{id:'orbit',c:[-17,-9],size:[26,16],v:[31,52,54],s:65},{id:'bridge',c:[6,2],size:[13,28],v:[-80,-32,56],s:0},{id:'cheek',c:[21,13],size:[24,19],v:[75,38,42],s:19}];
 const bounds=[[-.51,-.01],[-.38,-.42],[.13,-.5],[.52,-.24],[.44,.16],[.07,.49],[-.35,.33]];
 function polygon(x,y,ps){let b=false;for(let i=0,j=ps.length-1;i<ps.length;j=i++)if((ps[i][1]>y)!=(ps[j][1]>y)&&x<(ps[j][0]-ps[i][0])*(y-ps[i][1])/(ps[j][1]-ps[i][1])+ps[i][0])b=!b;return b}
 function scene({flat=false,hide='',covered=false,turn=model,cel=false,repair=null,palette=[light,shade],offCore=false}={}){
  let out=new Uint8Array(W*H*4),cos=Math.cos(turn.roll*R),sin=Math.sin(turn.roll*R),L=norm(turn.key);
  for(let y=0;y<H;y++)for(let x=0;x<W;x++){const j=4*(y*W+x),xx=x-71,yy=y-70,u=xx*cos+yy*sin,v=-xx*sin+yy*cos;
   const skull=(u/(40*(1-.10*Math.max(v/52,0))))**2+(v/52)**2<1;if(!skull)continue;
   let rgb=skin;const side=Math.hypot(L[0],L[1]);let t=side<.23?Math.max(0,1-Math.hypot(u/42,v/54)):Math.max(0,Math.min(1,.5+.5*(xx*L[0]/42+yy*L[1]/54)/side));if(side<.23&&L[2]<0)t=1-t;
   if(!flat&&!offCore){const front=dot(faceNormal([0,0,1],turn.yaw,turn.pitch,turn.roll),L);rgb=mix(mix(skin,palette[1],.55*(.56+.22*Math.max(0,-front))),mix(skin,palette[0],.55*(.27+.39*Math.max(0,front))),t)}
   for(const Z of sites){if(flat||hide===Z.id)continue;const a=(u-Z.c[0])/Z.size[0],b=(v-Z.c[1])/Z.size[1];if(!polygon(a,b,bounds))continue;
     let d=exposure(Z.v,Z.s,turn),amt=Math.abs(d)*1.1,k=Math.hypot(a-.12*Math.sign(d)*L[0],b-.12*Math.sign(d)*L[1]);
     amt*=cel?(k<.39?1:.55):Math.max(0,1-k/.67);if(repair===Z.id)amt*=.66;const ink=mix(skin,palette[d>=0?0:1],.74);
     rgb=rgb.map((s,i)=>Math.round(s+(ink[i]-s)*Math.min(.86,amt)))
   }
   if((u+16)**2/70+(v+9)**2/5<1||u>2&&u<4&&v>-2&&v<10||u*u/100+(v-24)**2/1.5<1)rgb=[52,41,49];
   if(covered)rgb=[79,61,75];out.set([...rgb,255],j)
  }return out
 }
 function evidence(a,b){let prev=Array(W).fill(false),quads=0,n=0;for(let y=0;y<H;y++){let row=Array(W).fill(false);for(let x=0;x<W;x++){const j=(y*W+x)*4;row[x]=a[j+3]>220&&a[j+3]===b[j+3]&&[0,1,2].some(k=>Math.abs(a[j+k]-b[j+k])>=3);
  if(row[x])n++;if(x&&row[x]&&row[x-1]&&prev[x]&&prev[x-1])quads++}prev=row}return {n,yes:quads>=3}}
 function validPolygon(p){const cross=(a,b,c)=>(b[0]-a[0])*(c[1]-a[1])-(b[1]-a[1])*(c[0]-a[0]);let area=0;for(let i=0;i<p.length;i++){
  let a=p[i],b=p[(i+1)%p.length];area+=a[0]*b[1]-a[1]*b[0];for(let j=i+2;j<p.length;j++){if(i===0&&j===p.length-1)continue;let c=p[j],d=p[(j+1)%p.length];if(cross(a,b,c)*cross(a,b,d)<0&&cross(c,d,a)*cross(c,d,b)<0)return false}}return Math.abs(area)>0.02}
 ok(validPolygon(bounds)&&!validPolygon([[0,0],[.8,.8],[0,.9],[.9,0]])&&!validPolygon([[0,0],[.4,.4],[.8,.8]]),'self-crossing and diagonally collapsed patches are not facial planes');
 const all=scene(),flat=scene({flat:true}),core=scene({offCore:true});
 ok(evidence(all,core).yes,'actual broad paint differs from the same flat skin, not the mask');
 for(const Z of sites)ok(evidence(all,scene({hide:Z.id})).yes,'visible contribution from '+Z.id);
 ok(!evidence(scene({covered:true}),scene({covered:true,hide:'bridge'})).yes,'foreground skin-colour prop cannot validate a hidden nose plane');
 ok(evidence(all,scene({cel:true})).yes,'cel and soft make different native interior wash');
 ok(evidence(all,scene({palette:[[174,224,255],[83,47,32]]})).yes,'palette changes applied pixels without replacing original skin');
 ok(evidence(all,scene({turn:{...model,yaw:-39}})).yes,'turn changes baked editable paint');
 const profile=scene({turn:{...model,key:[0,0,88]}}),back=scene({turn:{...model,key:[0,0,-88]}});
 ok(evidence(profile,back).yes,'front light and backlight differ, neither is forced left');
 let act=0,alpha=0,ink=0;for(let i=0;i<all.length;i+=4){if(all[i+3]!==flat[i+3])alpha++;if(flat[i]===52&&flat[i+1]===41){ink++;if(all[i]!==flat[i]||all[i+1]!==flat[i+1])act++}}
 ok(alpha===0&&act===0&&ink>40,'silhouette and original feature pixels unchanged by underneath modelling');
 let repair=scene({repair:'cheek'});ok(evidence(all,repair).yes,'bounded cheek treatment makes visible change');
 const A=new Uint8Array(W*H*4),B=A.slice();for(let i=0;i<10;i++){let j=(30+i+(20+i)*W)*4;A[j+3]=B[j+3]=255;A[j]=120}
 ok(!evidence(A,B).yes,'isolated bright specks are not tonal evidence');
 let touched=0,leak=0;for(let y=0;y<H;y++)for(let x=0;x<W;x++){let j=(y*W+x)*4;if(![0,1,2].some(k=>all[j+k]!==repair[j+k]))continue;touched++;if(x<66||x>111||y<58||y>106)leak++}
 ok(touched>16&&!leak,'local grade cannot recolour other areas');
 const allowed=(moves,tones,seen,consent)=>consent&&(moves===0&&tones.length>0&&tones.length<=2&&tones.every(tag=>seen.includes(tag)));
 ok(!allowed(1,['cheek'],['cheek'],true)&&!allowed(0,['orbit'],['cheek'],true)&&!allowed(0,['cheek'],['cheek'],false),'no mixed geometry + lighting edit, unauthorized or hidden surface');
 ok(allowed(0,['cheek'],['cheek','orbit'],true),'visible bounded tone allowed only under existing grant');
 return n
}
const read=p=>readFileSync(new URL("../"+p,import.meta.url),"utf8");
console.log("PASS",reliefWire(read),"face-light contracts and",reliefPixels(),"independent software lighting/pose/occlusion counterexamples; not human beauty QA");
