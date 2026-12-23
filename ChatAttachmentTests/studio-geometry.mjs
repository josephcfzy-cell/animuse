// node ChatAttachmentTests/studio-geometry.mjs; source-contract and independent CPU oracles, not Swift/Metal.
import {readFileSync} from "node:fs";
function geometryWiring(read){
 const g=read('Animuse/Core/StudioMotionGeometry.swift'),u=read('Animuse/UI/ChatAttachmentComposer.swift'),s=read('Animuse/App/ArtStudioMotionShelf.swift'),native=read('Animuse/Core/VectorPointAnimation.swift'),p=read('Animuse/Core/Pose.swift'),project=read('Animuse.xcodeproj/project.pbxproj'),host=read('ChatAttachmentTests/run.sh'),swift=read('ChatAttachmentTests/Checks.swift'),device=read('NativeTests/ChatAttachmentAcceptanceTests.swift');
 let n=0;function ok(v,m){if(!v)throw Error(m);n++}
 ok(u.includes('核对轮廓并迁移节点帧…')&&u.includes('inspect(h,base:base,leaf:leaf.id)')&&u.includes('StudioMotionGeometryReview.local.review(new,from:old,leaf:leaf,host:host,time:time)'),'user route');
 ok(u.includes('Button("应用到选中实例"){apply(p)}')&&u.includes('vm.project==p.host')&&u.includes('vm.revision==p.revision')&&u.includes('vm.mutate(label:"迁移选中原画轮廓和节点帧",coalesce:0)'),'two phase / race / undo');
 ok(u.includes('reviewJob?.cancel()')&&u.includes('ids.contains(p.base),ids.contains(p.target)')&&u.includes('vm.currentTime==p.time')&&u.includes('vm.docID != p.source'),'cancel and protected originals');
 ok(g.includes('Self.tagID(host.layers[i],Self.edition)==prior.header.id')&&g.includes('b.tags.contains(part)')&&g.includes('a.parentID==prior.root,b.parentID==root'),'real edition, semantic and scope');
 ok(g.includes('old.pointTopology==new.pointTopology')&&g.includes('a.map(\\.ref)==b.map(\\.ref)')&&g.includes('!changed.isEmpty,changed.count<=32')&&g.includes('delta[$0].length<=24'),'bounded same topology/roles');
 ok(g.includes('distance(to:a[first].position)>8')&&g.includes('guard zip(sub,peers).contains')&&g.includes('if welded && delta[start] != delta[end]')&&g.includes('(x>0)==(y>0)'),'anchors / near duplicates / closure');
 ok(g.includes('test.pointRig=o.pointRig')&&g.includes('guard test==o')&&g.includes('guard geom==n')&&g.includes('current.bounds==old.bounds')&&g.includes('o.gradient==nil'),'local rest, material not silently replaced');
 ok(g.includes('o.pointColors==nil')&&g.includes('o.styleLinks==nil')&&g.includes('dst.pointAnimation?.clothLayout==nil')&&g.includes('!dst.tags.contains(LiveCloth.enabled)'),'complex domains rejected');
 ok(g.includes('try Self.ancestorRoot(dest,host)==branch')&&g.includes('!q.maskStencils.contains{$0.source==dest.id}')&&g.includes('actual==mapped')&&g.includes('edits.append((mi,try Self.shiftedLeaf'),'paired private mask / edition');
 ok(g.includes('other.maskStencils.contains{$0.source==id}')&&g.includes('l.pathFollow?.guide != leaf')&&g.includes('q.jointPatch?.source != dest.id'),'shared external references');
 ok(g.includes('MeshBuilder.build(bounds:grid.bounds')&&g.includes('overrides:layer.weightOverrides')&&g.includes('MeshBuilder.triangle(at:p')&&p.includes('if a+b <= 1'),'actual mesh and painted field');
 ok(g.includes('q.ref.role == .controlOut ? 1:0')&&native.includes('ref.role == .controlOut ? 1 : 0')&&g.includes('abs($0-$1)<=1e-10'),'owner and equal affine coefficients');
 ok(g.includes('zip(track.keys[j].positions,delta).map{$0+$1}')&&g.includes('try track.validate(for:nextArt)')&&g.includes('try ProjectFile.validate(next)'),'absolute keyed rest delta and validate');
 ok(s.includes('change=try target.geometryCandidate(from:old,leaf:leaf,in:host)')&&s.includes('off.layers[i].visible=false;offNext.layers[i].visible=false')&&s.includes('try frame(off,t),d=try frame(offNext,t)'),'actual composited ablations');
 ok(s.includes('renderer.renderBGRA(project:p,time:t,width:w,height:h)')&&s.includes('640/max(')&&s.includes('guard pixels>=2')&&s.includes('host.camera.exposure==nil'),'pixel evidence and cap');
 ok(g.includes('guard !differs(noOld,noNew,i,2)')&&g.includes('width*height/6')&&g.includes('width*height*2/5')&&g.includes('t(keyTimes.min() ?? 0)'),'background regression, sample limits');
 const review=s.split('actor StudioMotionGeometryReview')[1];ok(!/URLSession|AIClient|pngData|FileManager|Data\(contentsOf/.test(review),'no geometry pixels leave local review');
 ok(project.includes('"StudioMotionGeometry.swift"')&&host.includes('LayerTransfer,StudioMotionGeometry,PortableMedia')&&swift.includes('count += try studioGeometry()')&&device.includes('testReviewedNativeGeometryChangesOnlyOneInstalledInstance'),'build inclusion / two native regression targets');
 return n
}
function geometryOracle(){
 let n=0;function ok(v,m){if(!v)throw Error(m);n++}
 const near=(x,y)=>Math.abs(x-y)<1e-9,add=(v,d)=>v.map((x,k)=>x+d[k]),dim=(a,b)=>a.map((x,k)=>x-b[k]);
 // PointEditing order: endpoint, incoming, outgoing even though SVG authors write c1,c2,end.
 const commands=[['M',[8,9]],['C',[20,4],[38,5],[43,10]],['Q',[51,20],[45,38]],['L',[8,39]],['Z']];
 const points=cs=>cs.flatMap(([op,...p],i)=>op==='Z'?[]:(op==='C'?[['anchor',p[2]],['in',p[1]],['out',p[0]]]:op==='Q'?[['anchor',p[1]],['in',p[0]]]:[['anchor',p[0]]]).map(([role,xy])=>({i,role,xy})));
 const pts=points(commands);ok(pts.length===7&&pts[3].role==='out'&&pts[3].xy[0]===20,'actual cubic slot order');
 const at=pts.map(p=>p.xy),delta=pts.map((p,i)=>i===2?[-1,3]:i===3?[2,1]:[0,0]),weights=[1,0.1,.7,.2];
 ok(weights[pts[3].i-1]!==weights[pts[3].i]&&weights[pts[2].i]===.1,'outgoing handle belongs to preceding command');
 const ks=[0,1,2].map((t,j)=>({uuid:'key'+j,t,hold:j===1,curve:[.1,.8],p:at.map(([x,y],i)=>[x+t*(i+1),y-2*t])}));
 const migrated=ks.map(k=>({...k,p:k.p.map((v,i)=>add(v,delta[i]))}));
 function sample(keys,t){if(t>=2)return keys[2].p;let i=Math.floor(t),a=keys[i],b=keys[i+1],f=t-i;f=a.hold?0:f*f*(3-2*f);return a.p.map((x,j)=>x.map((v,k)=>v+(b.p[j][k]-v)*f))}
 for(const t of [0,.13,.5,.99,1,1.75,2]){
  const a=sample(ks,t),b=sample(migrated,t);ok(a.every((x,i)=>dim(b[i],x).every((v,k)=>near(v,delta[i][k]))),'time '+t)
 }
 ok(ks.every((x,i)=>x.uuid===migrated[i].uuid&&x.hold===migrated[i].hold&&x.curve===migrated[i].curve),'key identity/timing immutable');
 ok(!near(sample(ks,1.5)[2][1]-at[2][1],sample(ks,1.5)[2][1]-add(at[2],delta[2])[1]),'unshifted absolute-key counterexample');
 function bary([x,y],w){return x+y<=1?(1-x-y)*w[0]+x*w[1]+y*w[2]:(1-y)*w[1]+(1-x)*w[2]+(x+y-1)*w[3]}
 for(const [a,b] of [[ [.2,.3],[.27,.34] ],[[.4,.55],[.45,.64]],[[.7,.7],[.8,.75]]]){
  ok(near(bary(a,[.6,.6,.6,.6]),bary(b,[.6,.6,.6,.6])),'uniform paint across triangulation');
  ok(!near(bary(a,[0,.7,.1,1]),bary(b,[0,.7,.1,1])),'same vertex IDs != same influence');
 }
 const W=72,H=56,base=[[7,6],[36,6],[36,41],[7,41]],rev=[[7,6],[31,9],[36,41],[7,41]],clip=[[3,3],[39,3],[39,45],[3,45]];
 function inside(x,y,pg){let v=false;for(let i=0,j=pg.length-1;i<pg.length;j=i++){const[a,b]=pg[i],[c,d]=pg[j];if((b>y)!==(d>y)&&x<(c-a)*(y-b)/(d-b)+a)v=!v}return v}
 const sibling=[[44,4],[64,4],[64,28],[44,28]];
 function image(pg,matte,hidden,shared=false){return Array.from({length:W*H},(_,i)=>{const x=i%W+.5,y=Math.floor(i/W)+.5;
   if(inside(x,y,sibling)&&(!shared||inside(x-27,y,matte)))return 119;
   return !hidden&&inside(x,y,pg)&&inside(x,y,matte)?221:0;})}
 function evidence(a,b,c,d){let changes=0,l=W,r=0,t=H,h=0;for(let i=0;i<a.length;i++){if(c[i]!==d[i])return -1;if(a[i]!==b[i]){if(a[i]===c[i]&&b[i]===d[i])return -1;changes++;let x=i%W,y=Math.floor(i/W);l=Math.min(l,x);r=Math.max(r,x);t=Math.min(t,y);h=Math.max(h,y)}}return changes>W*H/6||changes&&(r-l+1)*(h-t+1)>W*H*2/5?-1:changes}
 const img=image(base,clip,false),img2=image(rev,clip,false),off=image(base,clip,true),off2=image(rev,clip,true),proof=evidence(img,img2,off,off2);
 ok(proof>=2&&proof<W*H/6,'attributable silhouette');
 ok(evidence(off,off2,off,off2)===0,'hidden or subpixel has no proof');
 ok(evidence(img,img2,off,img2)===-1,'unrelated visible diff fails control');
 const bad=[[3,3],[12,3],[12,45],[3,45]];ok(evidence(image(base,clip,false,true),image(rev,bad,false,true),image(base,clip,true,true),image(rev,bad,true,true))===-1,'shared matte alters second instance');
 const invisible=image(rev,[[0,0],[1,0],[1,1],[0,1]],false);ok(evidence(img,invisible,off,off2)===-1,'excessive footprint rejected');
 const clean=off.slice(),far=off.slice();far[0]=221;far[W*H-1]=221;ok(evidence(clean,far,clean,clean)===-1,'sparse distant spill bounding box');
 return n
}
const read=p=>readFileSync(new URL("../"+p,import.meta.url),"utf8");
console.log("PASS",geometryWiring(read),"source contracts,",geometryOracle(),"geometry/skin/software-composite checks (not iOS)");
