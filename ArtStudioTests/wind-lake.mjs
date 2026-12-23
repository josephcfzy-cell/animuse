// node ArtStudioTests/wind-lake.mjs — no build, network, or model.
// Independent half-size software raster: paint polygons + a warped reflection split, a rock
// seam and a soft canopy; compare the actual patch and an independently rendered ablation.
import {readFileSync} from "node:fs";
function windPixels(read){
 const L=JSON.parse(read("ArtStudioTests/lake-fixture.json")),W=JSON.parse(read("ArtStudioTests/wind-fixture.json")),{camera:C,middle:M,bank:B}=L;
 const rgb=s=>[1,3,5].map(i=>parseInt(s.slice(i,i+2),16)),val=p=>Math.floor((54*p[0]+183*p[1]+19*p[2])/256),dist=(a,b)=>Math.hypot(...a.map((x,i)=>x-b[i])),add=(a,b)=>a.map((v,i)=>v+b[i]),lerp=(a,b,t)=>a.map((v,i)=>v*(1-t)+b[i]*t);
 const proj=(x,y,z)=>[C.center+C.focal*x/z,C.horizon+C.focal*(C.eye-y)/z],poly=(r,m=false)=>r.xs.map((x,i)=>proj(x,r.ys[i]*(m?-1:1),r.z));
 function inside(p,poly){let b=false;for(let i=0;i<poly.length;i++){const a=poly[i],c=poly[(i+1)%poly.length];if((a[1]>p[1])!==(c[1]>p[1])&&p[0]<a[0]+(p[1]-a[1])*(c[0]-a[0])/(c[1]-a[1]))b=!b}return b}
 const seg=(q,a,b)=>{const u=b.map((x,i)=>x-a[i]),n=q.map((x,i)=>x-a[i]),t=Math.max(0,Math.min(1,(u[0]*n[0]+u[1]*n[1])/(u[0]*u[0]+u[1]*u[1])));return Math.hypot(n[0]-t*u[0],n[1]-t*u[1])};
 const air=rgb(L.haze),water=rgb(L.water.color),M0=poly(M),MM=poly(M,true),bk=poly(B),f=poly(L.far),shore=MM[0][1],height=MM[2][1]-shore,apex=MM[2][0],ys=[.30,.58].map(k=>shore+k*height);
 const ref=[M.lit,M.shade].map(x=>lerp(rgb(x),water,L.water.mix/100).map(Math.round)),rock=[W.rock.lit,W.rock.shade].map(rgb),leaf=[W.crown.lit,W.crown.shade].map(rgb);
 const stone=proj(W.rock.x,W.rock.y,B.z),crown=proj(W.crown.x,W.crown.y,B.z);
 function waterAt(x,y){const z=C.focal*C.eye/(y-C.horizon),u=(x-C.center)*z/C.focal;return z>=L.water.near&&z<=L.water.far&&u>=L.water.left&&u<=L.water.right}
 function pixel(x,y,bank,mode){
  // Native coordinates at the centres of 800x450 raster pixels.
  let c=air;for(const [r,line] of [[L.far,f],[M,M0]])if(inside([x,y],line))c=rgb(x<line[2][0]?r.lit:r.shade);
  const behind=c;
  if(bank&&waterAt(x,y)&&!inside([x,y],M0)&&!inside([x,y],f))c=water;
  if(inside([x,y],MM)){
   let offset=0;for(const [i,cy] of ys.entries()){
    const amp=W.reach*(i===0?1:-1),t=Math.abs(y-cy);
    if(mode==='translated')offset=W.reach;
    else if(mode!=='calm'&&mode!=='glitter')offset+=amp*Math.max(0,Math.min(1,(13-t)/7))*(mode==='reversed'?-1:1);
   }
   if(bank||mode==='wrongOwner')c=ref[x<apex+offset?0:1];
   if(bank&&mode==='glitter'&&ys.some(cy=>Math.abs(cy-y)<2))c=[230,230,224];
  }
  if(bank&&inside([x,y],bk)){
   c=rgb(x<bk[2][0]?B.lit:B.shade);
   const [dx,dy]=[x-stone[0],y-stone[1]];
   if(Math.abs(dx)<=30&&Math.abs(dy+.45*dx)<=27)c=rock[mode!=='flatRock'&&Math.abs(dy+(mode==='wrongGrain'?-.45:.45)*dx)<=6?1:0];
   const X=x-crown[0],Y=y-crown[1],bend=Y*.25-5*(1-Y*Y/144);
   if(Math.abs(X)<34&&Math.abs(Y)<20){
    const t=Math.min(1,Math.max(0,(X+bend+20)/40));c=lerp(leaf[0],leaf[1],mode==='hardLeaf'?Number(t>.5):mode==='reversedLight'?1-t:t).map(Math.round);
   }
  }
  return mode==='orphan'&&!bank?pixel(x,y,true,'ok'):c??behind;
 }
 const sites=[];
 function site(key,p,ink,kind){sites.push({key,p,ink,kind})}
 for(const [i,cy] of ys.entries())for(const [row,dy] of [-18,0,18].entries())for(const [j,x] of [-W.reach-10,-W.reach/2,W.reach/2,W.reach+10].entries())
  site('gust'+i+row+j,[apex+x,cy+dy],ref[x<(row===1?(i===0?W.reach:-W.reach):0)?0:1],'water');
 for(const [i,x] of [-22,0,22].entries())for(const [j,dy] of [-14,0,14].entries())site('rock'+i+j,add(stone,[x,-x*.45+dy]),rock[j===1?1:0],'bank');
 for(const [i,y] of [-12,0,12].entries())for(const [j,x] of [-20,-10,0,10,20].entries())site('crown'+i+j,add(crown,[x+5*(1-y*y/144)-y*.25,y]),lerp(leaf[0],leaf[1],j/4),'bank');
 const fixed=[];for(const [k,r] of [L.far,M,B].entries())for(const mir of (k<2?[false,true]:[false])){
  const nodes=poly(r,mir);
  for(let i=0;i<4;i++){const a=nodes[i],b=nodes[i+1],dx=b[0]-a[0],dy=b[1]-a[1],n=Math.hypot(dx,dy);for(const t of [.33,.67])for(const d of [-12,0,12])fixed.push([a[0]+dx*t-dy*d/n,a[1]+dy*t+dx*d/n]);
   fixed.push(proj((r.xs[i]+r.xs[i+1])/2,(mir?-1:1)*.31*(r.ys[i]+r.ys[i+1]),r.z))
  }
 }
 function inspect(mode){
  const failures=new Set(),measured={};
  for(const {key,p,ink} of sites){
   const colors=[];for(let j=-2;j<=2;j++)for(let i=-2;i<=2;i++){
    const x=2*(Math.round(p[0]/2)+i)+1,y=2*(Math.round(p[1]/2)+j)+1,a=pixel(x,y,true,mode),b=pixel(x,y,false,mode);
    if(dist(a,ink)<=33&&a.some((v,k)=>Math.abs(v-b[k])>=14))colors.push(a)
   }
   if(colors.length<17){failures.add(key);continue}
   measured[key]=[0,1,2].map(i=>colors.reduce((s,c)=>s+c[i],0)/colors.length);
   if(key.startsWith('gust')){const bright=ink===ref[0],a=measured[key];if(dist(a,ref[bright?0:1])+8>=dist(a,ref[bright?1:0]))failures.add(key)}
  }
  for(let i=0;i<3;i++){
   const k='rock'+i,v=[0,1,2].map(j=>measured[k+j]);if(v.every(Boolean)&&Math.min(val(v[0]),val(v[2]))-val(v[1])<24)failures.add(k+'1');
   for(let j=1;j<5;j++){const k='crown'+i,a=measured[k+(j-1)],b=measured[k+j];if(a&&b&&val(a)-val(b)<6)failures.add(k+j)}
  }
  return [...failures];
 }
 let n=0;function ok(v,m){if(!v)throw Error(m);n++}
 ok(sites.length===48&&new Set(sites.map(s=>s.key)).size===48,'48 unique owned patch keys');
 ok(ys[1]-ys[0]>=50&&val(ref[0])-val(ref[1])>=22,'wind lanes and mixed facets distinguishable');
 for(const kind of ['water','bank']){
  const t=sites.filter(s=>s.kind===kind),shape=kind==='water'?MM:bk;
  ok(t.every(s=>inside(s.p,shape)&&shape.every((v,i)=>seg(s.p,v,shape[(i+1)%shape.length])>9)),'interior '+kind);
  ok(t.every(s=>fixed.every(p=>dist(s.p,p)>13)),'no old footprint conflicts: '+kind);
 }
 ok(sites.filter(s=>s.kind==='water').every(s=>[-7,7].every(dx=>[-7,7].every(dy=>waterAt(s.p[0]+dx,s.p[1]+dy)))),'all wind footprint rays hit finite basin');
 const result=inspect('ok');ok(!result.length,'positive native-scale wind, rock and canopy: '+result);
 for(const [mode,key] of [['calm','gust'],['glitter','gust'],['reversed','gust'],['translated','gust'],['wrongOwner','gust'],['wrongGrain','rock'],['flatRock','rock'],['hardLeaf','crown'],['reversedLight','crown'],['orphan','crown']])ok(inspect(mode).some(k=>k.startsWith(key)),mode+' must fail '+key);
 return n;
}
// Discrete affine colour script commutes (up to rounding) with compositing opaque RGB stops.
// Use actual arrays, including transparent edges, a graded ramp and a confined water patch.
function hourPixels(){
 const W=800,H=450,N=W*H*4,base=new Uint8Array(N),map=(c,h)=>c.map((v,i)=>Math.round(v*(h==='warm'?[.83,.80,.76]:[.63,.70,.84])[i])+(h==='warm'?[35,22,12]:[12,18,30])[i]);
 const ramp=(a,b,t)=>a.map((v,i)=>Math.round(v+(b[i]-v)*t)),dist=(a,b)=>Math.hypot(...a.map((v,i)=>v-b[i]));
 const rgb=(a,i)=>[a[i+2],a[i+1],a[i]],put=(a,i,c)=>{a[i]=c[2];a[i+1]=c[1];a[i+2]=c[0]};
 function paint(hour){
  const out=new Uint8Array(N);for(let y=0;y<H;y++)for(let x=0;x<W;x++){
   const i=(y*W+x)*4,t=(x%67)/66;let a=[185,196,189],b=[211,214,205];
   if(y>125+70*Math.sin(x/117)){a=[71,92,67];b=[124,133,87]}
   if(y>286){a=[45,77,91];b=[115,146,131]}
   put(out,i,ramp(hour?map(a,hour):a,hour?map(b,hour):b,t));out[i+3]=x<19?0:x<21?145:255;
  }return out;
 }
 function check(src,tar,h){
  let seen=0,changed=0;
  for(let y=0;y<H;y+=16)for(let x=0;x<W;x+=16){let count=0,bad=0;
   for(let j=y;j<Math.min(y+16,H);j++)for(let k=x;k<Math.min(x+16,W);k++){
    const i=(j*W+k)*4;if(Math.abs(src[i+3]-tar[i+3])>1)return false;if(src[i+3]<252)continue;
    seen++;count++;const a=rgb(src,i),b=rgb(tar,i);if(dist(map(a,h),b)>16)bad++;if(dist(a,b)>7)changed++;
   }if(bad>Math.max(2,Math.floor(count/18)))return false;
  }return seen>=W*H/8&&changed>=seen/4;
 }
 base.set(paint());const warm=paint('warm'),blue=paint('blue');
 let n=0;const ok=(v,m)=>{if(!v)throw Error(m);n++};
 for(const [name,v] of [['warm',warm],['blue',blue]]){
  ok(check(base,v,name),'natural graded layered fixture '+name);
  ok(!check(base,base,name),'ungraded copy '+name);
 }
 ok(!check(base,warm,'blue'),'wrong period');
 const bad=blue.slice();for(let y=320;y<328;y++)for(let x=355;x<363;x++){const i=(y*W+x)*4;put(bad,i,rgb(base,i))}
 ok(!check(base,bad,'blue'),'local bad water patch (global average would pass)');
 bad.set(blue);bad[3]=18;ok(!check(base,bad,'blue'),'single pixel changed opacity');
 ok(!check(new Uint8Array(N),new Uint8Array(N),'warm'),'transparent picture');
 for(let x=0;x<=255;x+=51)for(const h of ['warm','blue'])ok(map([x,x,x],h).every(v=>v>=0&&v<=255),'no channel clipping '+h+x);
 return n;
}
function windWiring(read){
 let n=0;const ok=(v,m)=>{if(!v)throw Error(m);n++};
 const a=read('Animuse/App/ArtStudioAgent.swift'),l=read('Animuse/App/ArtStudioLake.swift'),b=read('Animuse/App/ArtStudioLakeWind.swift'),v=read('Animuse/App/AppModel+ArtStudio.swift'),u=read('Animuse/UI/ChatView.swift'),p=read('Animuse/App/ArtStudioPipeline.swift');
 ok(u.includes('准备风纹湖山')&&a.includes('.windLake(brief)')&&a.includes('if case .windLake?=command {return true}'),'entry point');
 ok(v.includes('guard let studyStyle,visual')&&v.includes('command.acceptsLake(lake)')&&b.includes('case .lake:return value.wind==nil')&&b.includes('case .windLake:return value.wind != nil')&&v.includes('plan.proof=lake.route'),'explicit mode and vision consent');
 ok(l.includes('var wind:Wind? = nil')&&l.includes('if let wind {try validateWind(wind,base:base)}'),'legacy + validation before review');
 ok(l.includes('baseProbes+windProbes')&&l.includes('s+windSheet(id)')&&b.includes('case .reflection=q.domain'),'geometry and drawing sheet');
 ok(v.includes('lake.observe(q,full:full,without:control')&&l.includes('windFaults(colors,probes:ps)')&&b.includes('if let lit=c("1mp1"),let shade=c("1mp2")'),'real layer attribution plus actual reflected reference');
 ok(b.includes('Self.distance(actual,right)+8')&&b.includes('a.value-b.value<6')&&b.includes('min(a.value,d.value)-b.value<24'),'separate wind, soft light, rock gates');
 ok(p.includes('draft.plan.lake?.finding($0)')&&p.includes('hooks.protect(draft,candidate,window)')&&l.includes('target:q.part'),'bounded return to measured owner');
 for(const f of ['Animuse.xcodeproj/project.pbxproj','ArtStudioTests/run.sh','ArtStudioTests/run-turn-storage.sh','ArtRegistrationTests/run.sh'])ok(read(f).includes('ArtStudioLakeWind'),'source manifest '+f);
 ok(read('ArtStudioTests/Run.swift').includes('try windCases()')&&read('NativeTests/ArtStudioPreviewTests.swift').includes('testWindLakeMaterialSamplesUseNativeComposites'),'Swift behavioral fixtures wired');
 ok(b.includes('[0.30,0.58]')&&b.includes('shift=i==0 ? d : -d')&&b.includes('x<(row==1 ? shift:0)')&&b.includes('[-18.0,0,18]')&&b.includes('[-d-10,-d*0.5,d*0.5,d+10]'),'numeric water band registration vs raster fixture');
 ok(b.includes('-x*0.45+y')&&b.includes('x+bow-y*0.25')&&b.includes('5*(1-y*y/144)')&&b.includes('Double(j)/4'),'authored rock and canopy directions vs raster');
 const grad=read("Animuse/App/ArtStudioLakeGrade.swift"),local=v.split("func copyLakeColorScript")[1].split("/// Called")[0];
 ok(u.includes("另存时段光色（仅本机）")&&local.includes("src.publishedHandle==document")&&local.includes("file.unchanged()")&&local.includes("createDocument(next")&&!/ask\(|CloudWire|\.pictures\(|file.write\(/.test(local),"local published-source-only branch without model calls");
 ok(grad.includes("v(c.r,83,35),g:v(c.g,80,22),b:v(c.b,76,12)")&&grad.includes("v(c.r,63,12),g:v(c.g,70,18),b:v(c.b,84,30)"),"source grading coefficients vs independent rendered stops");
 ok(grad.includes("m.fill.map(pigment)")&&grad.includes("m.stroke.map(pigment)")&&grad.includes("ink.dropFirst(7)")&&grad.includes("pathPressure:m.pathPressure")&&grad.includes("copy.apply(next")&&v.includes("hour.verify(original,graded"),"typed pigment/alpha and actual comparison");
 ok(grad.includes("bad>max(2,count/18)")&&grad.includes("changed>=opaque/4")&&grad.includes("abs(Int(before[i+3])-Int(after[i+3]))<=1"),"tiled colour and alpha gate");
 for(const f of ["Animuse.xcodeproj/project.pbxproj","ArtStudioTests/run.sh","ArtStudioTests/run-turn-storage.sh","ArtRegistrationTests/run.sh"])ok(read(f).includes("ArtStudioLakeGrade"),"local grade manifest "+f);
 return n;
}
const read=p=>readFileSync(new URL("../"+p,import.meta.url),"utf8");
console.log("PASS",windWiring(read),"wiring checks and",windPixels(read)+hourPixels(),"independent geometry/raster/colour checks (not Metal)");
