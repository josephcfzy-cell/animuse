// node ArtStudioTests/lake-wiring.mjs -- no build, network or model. Independent analytic raster at native/2.
import {readFileSync} from "node:fs";
function replayLake(read){
 const L=JSON.parse(read('ArtStudioTests/lake-fixture.json')),R=[L.far,L.middle,L.bank],{camera:C,water:W}=L;
 let n=0;const ok=(v,m)=>{if(!v)throw Error(m);n++},rgb=s=>[1,3,5].map(i=>parseInt(s.slice(i,i+2),16)),dist=(a,b)=>Math.hypot(...a.map((v,i)=>v-b[i])),v=a=>(54*a[0]+183*a[1]+19*a[2])/256;
 const mix=(a,b,t)=>a.map((x,i)=>x+(b[i]-x)*t),project=(x,y,z)=>[(C.center+C.focal*x/z)/2,(C.horizon+C.focal*(C.eye-y)/z)/2],air=rgb(L.haze),water=rgb(W.color);
 function waterAt(x,y){const depth=C.focal*C.eye/(2*y-C.horizon),X=(2*x-C.center)*depth/C.focal;return depth>=W.near&&depth<=W.far&&X>=W.left&&X<=W.right}
 const shore=a=>project(0,0,a.z)[1],mid=(a,i)=>(a.ys[i]+a.ys[i+1])*.31, ridge=(a,ref)=>a.xs.map((x,i)=>project(x,ref?-a.ys[i]:a.ys[i],a.z)),top=Math.min(...R.flatMap(a=>ridge(a,false)).map(p=>p[1]))-15,bottom=Math.max(...R.slice(0,2).map(a=>ridge(a,true)[2][1]))+19;
 function waterPixel(a,k){return mix(rgb(k<2?a.lit:a.shade),water,W.mix/100).map(Math.round)}
 function pixel(x,y,omit,mode){
  let b=omit===0?null:air;
  function face(a,ref){const span=ridge(a,ref),s=shore(a);for(let i=0;i<4;i++){if(x<span[i][0]||x>span[i+1][0])continue;
   let edge=mix(span[i],span[i+1],(x-span[i][0])/(span[i+1][0]-span[i][0]))[1],base=s;
   if(ref&&mode==='horizon'){edge-=2*(s-C.horizon/2);base=C.horizon/2}
   if(y>=Math.min(edge,base)&&y<=Math.max(edge,base))return i}return -1}
  const source=(a,k)=>rgb(k<2?a.lit:a.shade);
  for(let k=0;k<2;k++)if(omit!==k){let a=R[k],i=face(a,false);if(i>=0)b=source(a,i)}
  if(omit!==2){
   if(waterAt(x,y)&&!R.slice(0,2).some(a=>{let s=ridge(a,false);return x>=s[0][0]&&x<=s[4][0]&&y<shore(a)})){
    b=water;for(const a of R.slice(0,2)){let i=face(a,true);if(i>=0&&mode!=='noMirror'&&mode!=='wrongOwner')b=mode==='noAttenuation'?source(a,i):waterPixel(a,i)}
   }
   const a=R[2],i=face(a,false);if(i>=0)b=mode==='flatBank'?rgb(a.lit):source(a,i)
  }
  // The same visible colour drawn on a disallowed underlying layer must not be accepted.
  if(mode==='wrongOwner'&&omit!==1){let i=face(R[1],true);if(i>=0)b=waterPixel(R[1],i)}
  return b;
 }
 function inspect(mode){let failed=[],colors=new Map();
  function sample(k,p,expect,owner,unchanged=false){
   const hits=[];for(let dy=-2;dy<=2;dy++)for(let dx=-2;dx<=2;dx++){const x=Math.round(p[0])+dx+.5,y=Math.round(p[1])+dy+.5,F=pixel(x,y,-1,mode),U=pixel(x,y,owner,mode);
    if(F&&(unchanged?(U&&dist(F,U)<4):((!U||Math.max(...F.map((v,i)=>Math.abs(v-U[i])))>=14)&&dist(F,expect)<=33)))hits.push(F)}
   if(hits.length<(unchanged?20:17)){failed.push(k);return}
   colors.set(k,hits[0]);
  }
  for(const [k,a] of R.slice(0,2).entries()){const X=ridge(a,false)[2][0];sample('air'+k,[X,top],air,0);sample('water'+k,[X,bottom],water,2)}
  for(const [k,a] of R.entries())for(const mirrored of (k<2?[false,true]:[false])){
   const str=k+(mirrored?'m':'s'),pts=ridge(a,mirrored),owner=mirrored?2:k;
   for(let i=0;i<4;i++){const ink=mirrored?waterPixel(a,i):rgb(i<2?a.lit:a.shade),x=(a.xs[i]+a.xs[i+1])/2,y=mid(a,i),p=project(x,mirrored?-y:y,a.z);
    sample(str+'p'+i,p,ink,owner);
    const d=pts[i+1].map((v,j)=>v-pts[i][j]),len=Math.hypot(...d),N=[-d[1],d[0]].map(v=>v/len*(mirrored?-1:1));
    for(let t of [.33,.67]){const s=mix(pts[i],pts[i+1],t),at=f=>s.map((v,j)=>v+N[j]*f);
     sample(str+'in'+i+t,at(6),ink,owner);
     const q=at(-6);
     if(mirrored||k===0)sample(str+'out'+i+t,q,mirrored?water:air,owner);
     else if(k===1||!waterAt(...q))sample(str+'out'+i+t,q,[],owner,true);
     else { // near bank exterior can reveal underlay OR the host's own open water.
      let prev=failed.length;sample('bankO',q,[],2,true);if(failed.length>prev){failed.pop();sample('bankW',q,water,2)}}
    }
   }
  }
  let prevD=-99,prevC=-99;
  for(let k=0;k<3;k++){const src=[0,1,2,3].map(i=>colors.get(k+'sp'+i));if(src.every(Boolean)){
   const lit=mix(src[0],src[1],.5),shade=mix(src[2],src[3],.5),D=dist(lit,air),C=v(lit)-v(shade);
   if(D<prevD+8||C<4||C<prevC+3)failed.push('atmos'+k);prevD=D;prevC=C;
   if(k<2)for(let i=0;i<4;i++){const mirror=colors.get(k+'mp'+i);if(mirror&&dist(mirror,mix(src[i],colors.get('water'+k)||water,W.mix/100))>24)failed.push('tint'+k+i)}
  }}
  return failed;
 }
 // Preflight all crest footprints against water extent and planned foreground layers.
 const polyNear=(q,poly,gap)=>{let odd=false;for(let i=0;i<poly.length;i++){const A=poly[i],B=poly[(i+1)%poly.length],d=B.map((x,j)=>x-A[j]),v=q.map((x,j)=>x-A[j]),t=Math.max(0,Math.min(1,(v[0]*d[0]+v[1]*d[1])/(d[0]*d[0]+d[1]*d[1])));if(Math.hypot(v[0]-t*d[0],v[1]-t*d[1])<=gap)return true;
 if((A[1]>q[1])!==(B[1]>q[1])&&q[0]<A[0]+d[0]*(q[1]-A[1])/d[1])odd=!odd}return odd};
 for(const [k,a] of R.slice(0,2).entries()){
 const t=ridge(a,true),st=[];for(let i=0;i<4;i++){const d=t[i+1].map((x,j)=>x-t[i][j]),l=Math.hypot(...d),n=[-d[1]/l,d[0]/l];for(let z of [.33,.67])for(let h of [-6,0,6]){let q=mix(t[i],t[i+1],z);st.push(q.map((v,j)=>v+n[j]*h))}}
 ok(st.every(q=>waterAt(...q)),a.part+' all reflection boundary rays land in water');
 ok(st.every(q=>!R.some(a=>polyNear(q,ridge(a,false),1.5))&&(!k?!polyNear(q,ridge(L.middle,true),1.5):true)),a.part+' all measured crest footprints survive occlusion');
 }
 const clean=inspect('correct');ok(!clean.length,'valid painted lake: '+clean);
 ok(inspect('horizon').some(a=>a.startsWith('0m')||a.startsWith('1m')),'global horizon flip');
 ok(inspect('noMirror').some(a=>a.includes('m')),'missing painted reflection');
 ok(inspect('noAttenuation').some(a=>a.includes('m')||a.includes('tint')),'unattenuated mirror colour');
 ok(inspect('wrongOwner').some(a=>a.startsWith('1m')),'right pigment but wrong native water layer');
 ok(inspect('flatBank').some(a=>a.startsWith('2s')||a==='atmos2'),'flattened sunlit bank');
 for(const a of R.slice(0,2)){const s=ridge(a,false),m=ridge(a,true);
  ok(s.every((p,i)=>Math.abs(2*shore(a)-p[1]-m[i][1])<1e-8&&p[0]===m[i][0]),a.part+' mirrored in world plane');
  ok(m.every(p=>waterAt(...p)),a.part+' finite reflected ray hits bounded lake');
 }
 ok(shore(L.middle)>shore(L.far)&&shore(L.far)>C.horizon/2,'separate shorelines, not horizon');
 ok(!waterAt(C.center/2,C.horizon/2-8)&&!waterAt(99999,330),'rays outside finite lake');
 return n;
}
function checkLake(read){
 const a=read('Animuse/App/ArtStudioLake.swift'),r=read('Animuse/App/ArtStudioAgent.swift'),v=read('Animuse/App/AppModel+ArtStudio.swift'),p=read('Animuse/App/ArtStudioPipeline.swift'),ui=read('Animuse/UI/ChatView.swift');
 let n=0;const ok=(b,s)=>{if(!b)throw Error(s);n++};
 ok(ui.includes('准备湖山原画')&&r.includes('.lake(brief)')&&v.includes('湖山原画须从原生边画边看入口单独授权'),'dedicated UI and consent');
 ok(v.includes('value.street==nil,value.proof==nil,let lake=value.lake')&&v.includes('plan.proof=lake.route'),'host supplies real route');
 ok(r.includes('lines.append(lake.sheet(part.id))')&&a.includes('Mirrored ridge outlines have DIFFERENT waterlines'),'wired native drawing directions');
 ok(a.includes('mirror ? -y:y')&&a.includes('camera.focal)*Double(camera.eye)/dy'),'virtual reflection and ray-plane hit');
 ok(a.includes('checks.allSatisfy(onWater)')&&a.includes('Self.inside($0,line(bank)'),'finite water, foreground visibility');
 ok(v.includes('lake.observe(q,full:full,without:control')&&a.includes('case .underlay:return unchanged()'),'existing layer ablations and outer silhouette');
 ok(a.includes('blended(source,waterSample).near(reflected,24)')&&a.includes('dist<$0+8')&&a.includes('delta<$0+3'),'actual measured reflected/material/atmospheric relationships');
 ok(p.includes('draft.plan.lake?.finding($0)')&&p.includes('hooks.protect(draft,candidate,window)'),'local repair and protected comparison');
 ok(r.includes('plain.lake=nil')&&v.includes('guard value.street==nil,value.lake==nil'),'ordinary routes do not gain certification');
 ok(read('Animuse.xcodeproj/project.pbxproj').includes('ArtStudioLake.swift')&&['ArtStudioTests/run.sh','ArtStudioTests/run-turn-storage.sh','ArtRegistrationTests/run.sh'].every(f=>read(f).includes('ArtStudioLake')),'target and all portable source lists');
 ok(read('NativeTests/ArtStudioPreviewTests.swift').includes('testLakeTerrainAndReflectionUseActualNativeStack')&&read('ArtStudioTests/Run.swift').includes('try await lakeRepair()'),'Metal and transactional regression fixtures registered');
 return n;
}
const read=p=>readFileSync(new URL("../"+p,import.meta.url),"utf8");
console.log("PASS",checkLake(read),"source checks and",replayLake(read),"independent lake raster/geometry tests (not Metal)");
