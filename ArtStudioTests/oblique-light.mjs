// Independent world-space oracle and tiny native-size/2 software raster. Not Swift/Metal execution.
import {readFileSync} from "node:fs";
function optics(read) {
 const scene=JSON.parse(read("ArtStudioTests/lit-street-fixture.json")),W=800,H=450;
 let n=0;const ok=(v,m)=>{if(!v)throw Error(m);n++};
 const dot=(a,b)=>a.reduce((s,x,i)=>s+x*b[i],0),dv=(a,b)=>a.map((x,i)=>x-b[i]),mix=(a,b,t)=>a.map((x,i)=>x+(b[i]-x)*t);
 function lens(shot){let high=shot==='high',low=shot==='low',sg=high?1:low?-1:0,c=scene.camera,eye=[c.x+sg*6,c.eye+sg*6,high?-5:low?4:0],
 yaw=(high?-4:low?4:0)*Math.PI/180,pitch=(high?-4:low?3:0)*Math.PI/180,
 right=[Math.cos(yaw),0,-Math.sin(yaw)],up=[-Math.sin(yaw)*Math.sin(pitch),Math.cos(pitch),-Math.cos(yaw)*Math.sin(pitch)],forward=[Math.sin(yaw)*Math.cos(pitch),Math.sin(pitch),Math.cos(yaw)*Math.cos(pitch)];
 function dir(d){const z=dot(d,forward);return [(c.vp+c.focal*dot(d,right)/z)/2,(c.horizon-c.focal*dot(d,up)/z)/2]}
 return {P:(x,y,z)=>dir(dv([x,y,z],eye)),V:dir,eye}}
 function model(a,shot){const {P,eye}=lens(shot),l=a.x,r=l+a.width,h=a.height,z=a.z,d=a.depth,k=eye[0]<l?l:r,
 V=[[l,h,z],[r,h,z],[k,h,z],[k,0,z],[k,h,z+d],[k,0,z+d],[l,0,z],[r,0,z]].map(p=>P(...p)),
 e=scene.sun[a.part],left=l+a.width*e.from/100,right=l+a.width*e.to/100,y=h*e.height/100,reach=e.reach,s=scene.sun,dx=reach*s.drift/100,dy=reach*s.drop/100,gap=Math.min(3.4,dy*.31);
 const canopy=[[left,y,z],[right,y,z],[right,y,z-reach],[left,y,z-reach]].map(p=>P(...p)),
 shadow=[[left,y,z],[right,y,z],[right+dx,y-dy,z],[left+dx,y-dy,z]].map(p=>P(...p));
 const stations=[.2,.5,.8].map(t=>{let X=left+(right-left)*t;return [P(X,y,z-reach),P(X+dx,y-dy+gap,z),P(X+dx,y-dy-gap,z)]});
 return {V,canopy,shadow,stations,e}
 }
 function inside(p,v){let a=false;for(let i=0,j=v.length-1;i<v.length;j=i++){let A=v[i],B=v[j];if((A[1]>p[1])!==(B[1]>p[1])&&p[0]<(B[0]-A[0])*(p[1]-A[1])/(B[1]-A[1])+A[0])a=!a}return a}
 const hex=s=>parseInt(s.slice(1),16), seg=(p,a,b)=>{let d=dv(b,a),v=dv(p,a);let t=Math.max(0,Math.min(1,dot(d,v)/dot(d,d)));return Math.hypot(...dv(p,mix(a,b,t)))};
 function render(shot,omit=null,mode='correct'){let buf=new Int32Array(W*H);buf.fill(-1);
 for(const a of [scene.middle,scene.near]){if(omit===a.part)continue;const {V,canopy:C,shadow:S,e}=model(a,shot),other=mode==='wrongCamera'?model(a,'base').shadow:S,
 sides=[[V[0],V[1],V[7],V[6]],[V[2],V[4],V[5],V[3]]],all=[...V,...C,...S];const b=[0,1].map(i=>[Math.floor(Math.min(...all.map(p=>p[i]))-2),Math.ceil(Math.max(...all.map(p=>p[i]))+2)]);
 for(let y=Math.max(0,b[1][0]);y<Math.min(H,b[1][1]+1);y++)for(let x=Math.max(0,b[0][0]);x<Math.min(W,b[0][1]+1);x++){
 let p=[x+.5,y+.5],c=null;if(inside(p,sides[0]))c=a.front;if(inside(p,sides[1]))c=a.side;
 if(mode!=='noCast' && inside(p,other))c=mode==='wrongMaterial'?'#A105DF':e.shade;if(inside(p,C))c=a.side;
 for(let [i,j] of [[0,1],[2,3],[2,4],[6,7]])if(seg(p,V[i],V[j])<=1.55)c=a.edge;
 if(seg(p,C[3],C[2])<=1.55)c=a.edge;if(c!==null)buf[y*W+x]=hex(c)
 }}return buf}
 function survey(shot,mode='correct'){let F=render(shot,null,mode),failed=[],patches=[];
 for(const a of [scene.middle,scene.near]){const U=render(shot,a.part,mode),q=model(a,shot),C=q.canopy;
 function at(x,y,color){let i=y*W+x;return F[i]===hex(color)&&U[i]!==F[i]}
 function patch(p,c){let count=0;for(let x=-2;x<=2;x++)for(let y=-2;y<=2;y++)count+=at(Math.round(p[0])+x,Math.round(p[1])+y,c)?1:0;return count>=17}
 for(let [i,[p,d,b]] of q.stations.entries()){let delta=dv(C[2],C[3]),length=Math.hypot(...delta),nx=-delta[1]/length,ny=delta[0]/length;
 const rim=[0,-1,1,-2,2,-3,3].some(v=>{let x=Math.round(p[0])+Math.round(nx*v),y=Math.round(p[1])+Math.round(ny*v),tx=Math.round(-ny*2),ty=Math.round(nx*2);
 return at(x,y,a.edge)&&at(x+tx,y+ty,a.edge)&&at(x-tx,y-ty,a.edge)});
 if(!rim)failed.push(a.part+i+' rim');if(!patch(d,q.e.shade))failed.push(a.part+i+' shadow');else patches.push(q.e.shade);
 if(!patch(b,a.front))failed.push(a.part+i+' wall');else patches.push(a.front)}
 // Legacy material samples must STILL be visible in the lit drawing.
 for(const [f,y] of [[.27,.33],[.52,.67],[.76,.47]]){const P=lens(shot).P,sideX=lens(shot).eye[0]<a.x?a.x:a.x+a.width;
 if(!patch(P(a.x+a.width*f,a.height*y,a.z),a.front))failed.push(a.part+' legacy face');
 if(!patch(P(sideX,a.height*y,a.z+a.depth*f),a.side))failed.push(a.part+' legacy side')}
 }return {failed,patches}}
 function align(a,b,v){let x=dv(a,v),y=dv(b,v);return Math.abs(x[0]*y[1]-x[1]*y[0])<1e-6}

function touching(p,poly,m){let signs=poly.map((v,i)=>{let b=poly[(i+1)%poly.length],d=dv(b,v);return ((p[0]-v[0])*d[1]-(p[1]-v[1])*d[0])/Math.hypot(...d)});return !(signs.some(d=>d>m)&&signs.some(d=>d< -m))}
for(let shot of ['base','high','low'])for(let a of [scene.near,scene.middle]){const q=model(a,shot),{P}=lens(shot),v=q.V;let all=[];
for(let [i,j] of [[0,1],[2,3],[2,4],[6,7]])for(let f of [.1,.3,.5,.7,.9])all.push(mix(v[i],v[j],f));
for(let [f,k] of [[.27,.33],[.52,.67],[.76,.47]])all.push(P(a.x+a.width*f,a.height*k,a.z),P(a.x+a.width,a.height*k,a.z+a.depth*f));
ok(all.every(p=>!touching(p,q.canopy,2)&&!touching(p,q.shadow,2)),shot+' '+a.part+' all old facade probes still visible');
ok(q.stations.every(([rim,d,l])=>Math.hypot(...dv(d,l))>=6&&!touching(d,q.canopy,2)&&!touching(l,q.canopy,2)&&touching(d,q.shadow,0)&&!touching(l,q.shadow,2)),shot+' '+a.part+' every paired wall footprint visible');
}  const base=survey('base');ok(!base.failed.length,'base shadow: '+base.failed);ok(base.patches.length===12,'12 extra measured colors');
 for(const shot of ['high','low']){let q=survey(shot);ok(!q.failed.length,shot+' physical evidence: '+q.failed);ok(q.patches.join()===base.patches.join(),shot+' swatches');
 const {V}=model(scene.near,shot),L=lens(shot);ok(align(V[2],V[4],L.V([0,0,1])),shot+' depth VP');ok(align(V[0],V[1],L.V([1,0,0])),shot+' frontage VP');ok(align(V[2],V[3],L.V([0,1,0])),shot+' vertical VP');
 ok(Math.abs(L.V([0,0,1])[1]-scene.camera.horizon/2)>15,shot+' horizon is not principal point');
 ok(survey(shot,'wrongCamera').failed.length>0,shot+' pasted source-space shadow rejected');
 ok(survey(shot,'noCast').failed.length>=6,shot+' unpainted shadow rejected');ok(survey(shot,'wrongMaterial').failed.length>=6,shot+' material drift rejected')}
 return n
}
function wiring(read){
 let a=read("Animuse/App/ArtStudioAgent.swift"),v=read("Animuse/App/AppModel+ArtStudio.swift"),s=read("Animuse/App/ArtStudioTurnStore.swift"),ui=read("Animuse/UI/ChatView.swift"),n=0;
 function ok(b,m){if(!b)throw Error(m);n++}
 ok(ui.includes("准备光影建筑原画")&&a.includes('return .oblique(.high)')&&a.includes('return .oblique(.low)'),"explicit UI / parser");
 ok(v.includes("scene.camera.angle==nil,(scene.sun != nil)==lit")&&v.includes("guard let studyStyle,visual"),"host-only camera, fresh authorization");
 ok(a.includes("z-stationZ")&&a.includes("sin(v)*y+cos(v)*b")&&a.includes("q.0/q.2"),"depth-correct projection");
 ok(a.includes("camera.eye+=right ? 6 : -6")&&a.includes("n.camera.angle=angle")&&a.includes("不假设已有屋顶原画"),"bounded shot and unsupported visibility rejected");
 ok(a.includes("Self.touches(dark,q.canopy")&&a.includes("hides(near,$0.p)")&&a.includes("Self.touches(p.p,q.shadow"),"occlusion guards");
 ok(a.includes("x0+drift,y-drop+gap")&&a.includes("x0+drift,y-drop-gap")&&a.includes("52+3*k+1"),"paired ray-plane cast evidence");
 ok(a.includes("b.value-a.value<18")&&a.includes("lightProbes:[Probe]")&&v.includes("measured.1.count==scene.referenceCount"),"rendered patch measurements including view comparison");
 ok(s.includes("street-oblique-")&&s.includes("angle:origin.angle).url==url")&&s.includes("scene.moved(right:origin.right,angle:origin.angle"),"source-bound independent angle storage");
 ok(a.includes("lines.append(street.lensGuide)")&&a.includes("lines.append(light)")&&v.includes("reference:cameraReference"),"painting and recheck wired");
 return n;
}
const read=p=>readFileSync(new URL("../"+p,import.meta.url),"utf8");
console.log("PASS",wiring(read),"source checks;",optics(read),"camera and shadow software-raster checks (not Metal)");
