// Node, no Swift build, network, model or credentials. Software oracle is not the Metal renderer.
import {readFileSync} from "node:fs";
function checkStreet(read) {
 const a=read("Animuse/App/ArtStudioAgent.swift"),v=read("Animuse/App/AppModel+ArtStudio.swift"),pipe=read("Animuse/App/ArtStudioPipeline.swift"),disk=read("Animuse/App/ArtStudioTurnStore.swift"),ui=read("Animuse/UI/ChatView.swift");
 let n=0;function ok(b,s){if(!b)throw Error(s);n++}
 ok(a.includes("环境换机位：右移")&&ui.includes("建筑街景 · 空间母版与机位"),"real typed route and menu");
 ok(v.includes("let studyStyle,visual else")&&v.includes("src.study?.style==studyStyle")&&ui.includes("不发送源图"),"fresh exact consent");
 ok(v.includes("src.publishedHandle==document,src.alternate==nil")&&v.includes("source:PortableMedia.fingerprint(bytes)")&&v.includes("turnFence={try sourceFile.unchanged()}"),"canonical task, immutable source");
 ok(a.includes("n.camera.x+=right ? 8 : -8")&&a.includes("near.z+near.depth+6<=middle.z")&&a.includes("camera.focal"),"world geometry and host camera");
 ok(a.includes("!points(middle).contains(where:{hides(near,$0.p)})"),"reject planned impossibility before painting");
 ok(a.includes("lines.append(street.sheet(part.id))")&&v.includes("plan.proof=scene.route"),"projected guide in native paint calls");
 ok(v.includes("let control=try frame(without")&&v.includes("Street.evidence(q,full:full,without:control")&&v.includes("for id in Set(proof.nodes"),"same leave-one-out render budget");
 ok(a.includes("contributes($0) && color($0).near(expected")&&a.includes("guard count>=17"),"directional ink and real material footprint");
 ok(v.includes("measured.1.count==scene.referenceCount")&&v.includes("reference:cameraReference")&&a.includes("old.near(now,24)"),"source-target real material comparison");
 ok(pipe.includes("draft.plan.street?.finding($0)")&&pipe.includes("hooks.protect(draft,candidate,window)")&&pipe.includes("faults.isSubset(of:$0)"),"old protected local rollback extended");
 ok(v.includes("file=try ArtDraftFile(cameraOf:sourceFile,right:right,angle:move.angle)")&&disk.includes("street-right.json")&&disk.includes("library.stagePublication")&&disk.includes("completeFileProtectionUntilFirstUserAuthentication"),"separate task scratch + reservation");
 ok(v.includes("let pub=draft.publishedHandle")&&v.includes("不重复调用模型")&&v.includes("cameraReference != nil,command.cameraMove != nil"),"cache and fresh-target fence");
 ok(disk.includes("PortableMedia.fingerprint(bytes).sha256==origin.source")&&disk.includes("ArtDraftFile(cameraOf:home,right:origin.right,angle:origin.angle).url==url")&&read("ArtStudioTests/TurnDisk.swift").includes("camera reuses reservation after cold restart"),"cold reservation, target and exact source bound at publication");
 ok(read("NativeTests/ArtStudioPreviewTests.swift").includes("testTwoStreetCamerasAreMeasuredFromNativePaint")&&read("ArtStudioTests/Run.swift").includes("try streetCases()"),"hosted native and Swift regressions registered");
 return n;
}
function replayStreet(read) {
 const scene=JSON.parse(read("ArtStudioTests/street-fixture.json")),W=800,H=450;
 let n=0;function ok(b,s){if(!b)throw Error(s);n++}
 const plus=(a,b,f=1)=>[a[0]+b[0]*f,a[1]+b[1]*f],sub=(a,b)=>[a[0]-b[0],a[1]-b[1]];
 function view(x){let C=scene.camera;return (X,Y,Z)=>[(C.vp+C.focal*(X-x)/Z)/2,(C.horizon+C.focal*(C.eye-Y)/Z)/2]}
 function shape(a,x){const P=view(x),l=a.x,r=l+a.width,f=a.z,b=f+a.depth,h=a.height,s=x<l?l:r;return [P(l,h,f),P(r,h,f),P(s,h,f),P(s,0,f),P(s,h,b),P(s,0,b),P(l,0,f),P(r,0,f)]}
 const layers=[scene.middle,scene.near],edges=[[0,1],[2,3],[2,4],[6,7]];
 const val=s=>Number.parseInt(s.slice(1),16),ray=(p,poly)=>{let inside=false;for(let i=0,j=poly.length-1;i<poly.length;j=i++){let a=poly[i],b=poly[j];if((a[1]>p[1])!==(b[1]>p[1])&&p[0]<(b[0]-a[0])*(p[1]-a[1])/(b[1]-a[1])+a[0])inside=!inside}return inside};
 function make(x,omit=null,strip=false){const frame=new Int32Array(W*H);frame.fill(-1);
 for(let a of layers){if(omit===a.part)continue;let V=shape(a,x),body=[V[0],V[1],V[7],V[6]],side=[V[2],V[4],V[5],V[3]];
 const lo=[0,1].map(i=>Math.floor(Math.min(...V.map(p=>p[i]))-2)),hi=[0,1].map(i=>Math.ceil(Math.max(...V.map(p=>p[i]))+2));
 for(let y=lo[1];y<=hi[1];y++)for(let j=lo[0];j<=hi[0];j++){let p=[j+.5,y+.5],color=null;
 if(ray(p,body))color=a.front;if(ray(p,side))color=a.side;
 for(let [i,k] of edges){if(strip&&a.part==='middle'&&i===2&&k===4)continue;let z=V[i],d=sub(V[k],z),v=sub(p,z),t=Math.min(1,Math.max(0,(v[0]*d[0]+v[1]*d[1])/(d[0]**2+d[1]**2)));if(Math.hypot(v[0]-d[0]*t,v[1]-d[1]*t)<=1.6)color=a.edge}
 if(color!==null)frame[y*W+j]=val(color)
 }}return frame}
 function inspect(x,renderAt=x,strip=false){const F=make(renderAt,null,strip),faults=[],swatches=[];
 for(let a of layers){const U=make(renderAt,a.part,strip),V=shape(a,x);
 function ink(j,y,color){let i=y*W+j;return F[i]===val(color)&&U[i]!==F[i]}
 for(let [i,k] of edges){let d=sub(V[k],V[i]),L=Math.hypot(...d),nx=-d[1]/L,ny=d[0]/L;
 for(let t of [.1,.3,.5,.7,.9]){let p=plus(V[i],d,t),hit=false;
 for(let off of [0,-1,1,-2,2,-3,3]){let j=Math.round(p[0])+Math.round(nx*off),y=Math.round(p[1])+Math.round(ny*off),tx=Math.round(-ny*2),ty=Math.round(nx*2),dx=Math.round(nx*3),dy=Math.round(ny*3);
 if(ink(j,y,a.edge)&&ink(j+tx,y+ty,a.edge)&&ink(j-tx,y-ty,a.edge)&&(F[(y+dy)*W+j+dx]!==F[y*W+j]||F[(y-dy)*W+j-dx]!==F[y*W+j])){hit=true;break}}
 if(!hit)faults.push([a.part,i,k,t])}}
 for(let [t,u] of [[.27,.33],[.52,.67],[.76,.47]])for(let side of [false,true]){let p=view(x)(side?(x<a.x?a.x:a.x+a.width):a.x+a.width*t,a.height*u,side?a.z+a.depth*t:a.z),count=0;
 for(let dy=-2;dy<=2;dy++)for(let dx=-2;dx<=2;dx++)count+=ink(Math.round(p[0])+dx,Math.round(p[1])+dy,side?a.side:a.front)?1:0;
 if(count>=17)swatches.push(side?a.side:a.front);else faults.push([a.part,side?'side':'front',t])}
 }return {faults,swatches}}
 const s=inspect(0);ok(!s.faults.length,"source paint evidence "+JSON.stringify(s.faults));ok(s.swatches.length===12,"source real material patches");
 for(let x of [-8,8]){let t=inspect(x);ok(!t.faults.length,"correct moved camera "+x+JSON.stringify(t.faults));ok(t.swatches.join()===s.swatches.join(),"material consistency "+x);
 ok(inspect(x,0).faults.length>=10,"old screen geometry fails at new view "+x)}
 ok(inspect(0,0,true).faults.some(v=>v[0]==="middle"&&v[1]===2&&v[2]===4),"missing receding cornice");
 let m=shape(scene.middle,0),near=shape(scene.near,0),vp=[scene.camera.vp/2,scene.camera.horizon/2];
 for(let q of [near,m]){const a=sub(q[4],q[2]),b=sub(vp,q[2]);ok(Math.abs(a[0]*b[1]-a[1]*b[0])<1e-8,"perspective convergence")}
 ok(Math.abs(shape(scene.near,8)[0][0]-near[0][0])>Math.abs(shape(scene.middle,8)[0][0]-m[0][0]),"actual differential parallax");
 const value=s=>{let k=val(s);return (54*(k>>16)+183*((k>>8)&255)+19*(k&255))/256};ok(layers.every(a=>value(a.front)-value(a.side)>28),"shared light direction");ok(layers.every(a=>value(a.side)-value(a.front)<0),"reversed key rejected");return n;
}
const read=p=>readFileSync(new URL("../"+p,import.meta.url),"utf8");
console.log("PASS",checkStreet(read),"source checks;",replayStreet(read),"independent software projection/paint checks (not Metal)");
