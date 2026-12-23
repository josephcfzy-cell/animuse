// node ChatAttachmentTests/studio-assets.mjs; no build, file writes, model or renderer.
// Independent painter/shot oracle: stable semantic addresses are NOT instance UUIDs.
import {readFileSync} from "node:fs";
function studioWiring(read){
 const files=['Animuse/Core/LayerTransfer.swift','Animuse/App/ArtStudioMotionShelf.swift','Animuse/App/ChatAttachment.swift','Animuse/App/ChatAttachmentDraft.swift','Animuse/IO/ChatAttachmentImporter.swift','Animuse/UI/ChatAttachmentComposer.swift','Animuse/UI/ChatView.swift','Animuse/App/AppModel+FilmAgent.swift','Animuse/App/DirectorStage.swift','Animuse/Core/SVGScene+Build.swift'];
 const [x,s,a,d,i,u,v,film,stage,svg]=files.map(read);let n=0;
 function ok(v,m){if(!v)throw Error(m);n++}
 ok(v.includes('StudioMotionShelf.register(document:doc,task:vm.activeChatSessionID)')&&u.includes('本机分层原画')&&u.includes('StudioMotionShelf.read(h.id)'),'owner registers then selects');
 ok(s.includes('d.publishedHandle==document')&&s.includes('d.master.project()')&&s.includes('try side.unchanged()')&&!s.includes('vm.project'),'native private source');
 ok(s.includes('svg.export(document:document,task:task)')&&s.includes('out.document==document')&&s.includes('try svg.check()'),'verified pinned SVG and owner');
 ok(svg.includes('doc.strict,node === doc.root,let raw=c.rawID')&&s.includes('Set(semantic.values)==Set(out.master.groups.map(\\.id))'),'semantic SVG grouping by actual author ID');
 ok(s.includes('index.count<32')&&s.includes('bytes.count<=limit')&&s.includes('size+bytes.count<=64*1024*1024')&&s.includes('isExcludedFromBackup=true'),'local bounded storage');
 ok(x.includes('src.assets.isEmpty,src.bones.isEmpty')&&x.includes('src.transparentBackground')&&x.includes('l.kind')&&x.includes('rest==p.sortedLayers'),'restricted source and original paint order');
 ok(x.includes('slot+id.uuidString,edition+header.id.uuidString,owner+header.origin.uuidString')&&x.includes('let instance=Set(candidate.descendants(ofLayer:id))')&&x.includes('guard expected==copied'),'stable slot vs unique local identity');
 ok(x.includes('try StudioMotionAsset.verifyCopies(contents.layers,map:layers,in:draft)')&&x.includes('new.art==l.art,new.visible==l.visible')&&x.includes('mapped==new.maskStencils')&&x.includes('new.followsMaterialSurface==l.followsMaterialSurface'),'verify each transfer and original mask operation');
 ok(x.includes('expected.count==registeredPainterOrder.count')&&x.includes('draft.sortedLayers.filter({members.contains($0.id)}).map(\\.id)==expected'),'actual painter order also checked on second actor transfer');
 ok(i.indexOf('if let art=item.studio') < i.indexOf('guard let input = item.inputs.first')&&i.includes('try account(item.byteCount);try state.stageArt')&&a.includes('studioBytes')&&a.includes('v.inputs.isEmpty'),'explicit basket before file decoder, size accounted');
 ok(a.includes('if film {try useActor(id)')&&film.includes('sources.append(.branch(assets.actorIDs[i]))')&&stage.includes('let transfer = try LayerTransfer(id,from:original)'),'actual director actor branch, not fabricated rig');
 ok(a.includes('enum Backdrop {case pixels(ChatPlate),vector(StudioMotionAsset)}')&&d.includes('assets.backdropCount = result.backdropCount')&&a.includes('assignments.lastIndex(of:i)')&&a.includes('p.layers[root].timelineBlock = TimelineBlock(gates:gates)'),'mixed attachment order, one vector per set');
 ok(a.includes('case let .vector(asset):')&&a.includes('asset.paste(into:&p,name:name,background:true)')&&a.includes('span.end<p.duration')&&!a.split('case let .vector(asset):')[1].split('if named')[0].includes('ChatPlate('),'vector background is not flattened');
 ok(x.includes('header.origin==prior.header.origin')&&x.includes('Self.tagID(host.layers[i],Self.edition)==prior.header.id')&&x.includes('instance(mask)==branch')&&x.includes('guard remapped==applied'),'family/edition/mask-instance conflict gate');
 ok(x.includes('guard check==a')&&x.includes('candidate==b')&&x.includes('dst.shapes[j].fillHex=b.fillHex;dst.shapes[j].strokeHex=b.strokeHex')&&x.includes('next.layers[i].art=dst'),'retint keeps current slots and motion, no geometry replacement');
 ok(x.includes('!host.paintReadOnlyLayers.contains(leaf)')&&x.includes('a.pointColors==nil,a.ink==nil,a.motionShade==nil')&&u.includes('vm.mutate(label:"回填原画分层实色"'),'explicit one-leaf undo');
 ok(film.includes('guard assets.source == nil, assets.actorIDs.isEmpty, !assets.hasBackdrop, assets.basketID == nil')&&d.includes('$0.studio != nil || $0.kind == .psd')&&u.includes('vm.docID==h.document'),'no implicit image upload or original mutation');
 ok(read('Animuse.xcodeproj/project.pbxproj').includes('ArtStudioMotionShelf.swift')&&read('ChatAttachmentTests/Checks.swift').includes('try await studioAssets()')&&read('NativeTests/ChatAttachmentAcceptanceTests.swift').includes('testRegisteredLayeredArtMatchesNativeMaskPixelsAfterTransfer'),'target + behavioral fixtures');
 return n;
}
function studioPixels(){
 let n=0;const ok=(v,s)=>{if(!v)throw Error(s);n++},copy=v=>JSON.parse(JSON.stringify(v)),same=(a,b)=>JSON.stringify(a)===JSON.stringify(b);
 const root={id:'folder',kind:'group'},mask={id:'mask',kind:'vector',parent:'folder',z:1,visible:false,box:[8,3,24,14],color:[255,255,255],alpha:1};
 const fg={id:'leaf',kind:'vector',parent:'folder',z:5,visible:true,box:[1,1,29,17],color:[178,83,55],alpha:.72,mask:'mask'};
 const sky={id:'rear',kind:'vector',parent:'folder',z:2,visible:true,box:[4,2,27,16],color:[65,113,167],alpha:.45};
 const src=[root,mask,fg,sky],original=JSON.stringify(src);
 function install(rows,instance,edition='v1'){
  const map=new Map(rows.map(r=>[r.id,instance+'/'+r.id]));
  return rows.map(r=>({...copy(r),id:map.get(r.id),slot:r.id,instance,edition,
   parent:r.parent?map.get(r.parent):null,mask:r.mask?map.get(r.mask):null,keys:[],weights:[]}))
 }
 function render(rows,wrongOrder=false){
  let out=[];const contains=(a,x,y)=>x>=a[0]&&x<a[2]&&y>=a[1]&&y<a[3],draw=rows.filter(r=>r.kind==='vector'&&r.visible).sort((a,b)=>(a.z-b.z)*(wrongOrder?-1:1));
  for(let y=0;y<18;y++)for(let x=0;x<32;x++){let acc=[0,0,0,0];
   for(const row of draw)if(contains(row.box,x,y)){
    const matte=row.mask&&rows.find(z=>z.id===row.mask);if(row.mask&&(!matte||!contains(matte.box,x,y)))continue;
    acc=[0,1,2,3].map(k=>(k===3?255:row.color[k])*row.alpha+acc[k]*(1-row.alpha))
   }out.push(acc.map(Math.round));
  }return out;
 }
 const a=install(src,'shot-instance-A'),b=install(src,'shot-instance-B');
 ok(a[2].id!==b[2].id&&a[2].slot===b[2].slot,'stable source slot, isolated local IDs');
 ok(a[2].mask===a[1].id&&b[2].mask===b[1].id&&a[2].mask!==b[2].mask,'mask rebound per instance');
 const full=render(src);ok(same(full,render(a))&&same(full,render(b)),'original corresponds pixel-for-pixel including transparency');
 ok(full.some(p=>p[3]===0)&&full.some(p=>p[3]>0&&p[3]<255),'transparent margin and semi-transparent overlap');
 ok(!same(full,render(a,true)),'incorrect painter order visible');
 const bad=copy(a);bad[2].mask='original-mask';ok(!same(full,render(bad)),'orphan mask breaks full render');
 const escaped=copy(a);escaped[1].box=[0,0,4,4];ok(!same(full,render(escaped)),'shifted matte caught');
 function active(assign,cut){const visible=new Map();for(const i of new Set(assign))visible.set(i,cut>=0&&cut<assign.length&&assign[cut]===i);return [...visible].filter(e=>e[1]).map(e=>e[0])}
 const scene=[0,1,0],keys=scene.map((_,i)=>active(scene,i));
 ok(same(keys,[[0],[1],[0]])&&new Set(scene).size===2,'returning backdrop reused instead of three per-shot copies');
 ok(!active(scene,3).length&&!active(scene,-1).length,'outside program disappears');
 function frame(t){return t<0||t>=144?[]:active(scene,t<48?0:t<96?1:2)}
 for(const [t,v] of [[0,[0]],[47,[0]],[48,[1]],[95,[1]],[96,[0]],[143,[0]],[144,[]]])ok(same(frame(t),v),'gate at '+t);
 // Model the strict colour-only merge against frozen preimage. Destination geometry remains in place.
 function retint(rows,slot,base,rev,variant='v1'){
  const dst=copy(rows),l=dst.find(r=>r.slot===slot),o=base.find(r=>r.id===slot),v=rev.find(r=>r.id===slot);
  if(!l||!o||!v||l.edition!==variant||!same(l.color,o.color)||!same(l.box,o.box)||!same({...o,color:v.color},v))throw Error('conflict');
  if(l.mask&&!rows.some(r=>r.id===l.mask&&r.slot===o.mask&&r.instance===l.instance))throw Error('mask');
  l.color=v.color;l.edition='v2';return dst
 }
 a[2].keys=[[0,0],[24,14]];a[2].weights=[.4,.6];const edited=copy(src);edited[2].color=[54,137,94];
 const fixed=retint(a,'leaf',src,edited);
 ok(same(render(fixed),render(edited))&&!same(render(fixed),full),'only expected colour changes');
 ok(same(fixed[2].keys,a[2].keys)&&same(fixed[2].weights,a[2].weights)&&fixed[2].id===a[2].id,'place, tracks and weights preserved');
 ok(fixed.filter(r=>r.slot!=='leaf').every(r=>same(r,a.find(x=>x.id===r.id)))&&same(render(b),full),'sibling and second shot remain independent');
 ok(same(render(copy(fixed)),render(fixed))&&original===JSON.stringify(src),'round trip + immutable original');
 for(const test of ['topology','local-colour','alpha','edition','slot','foreign-mask']){
  let dst=copy(a),v=copy(edited),slot='leaf',version='v1';
  if(test==='topology')v[2].box=[0,0,8,8];if(test==='local-colour')dst[2].color=[0,1,2];if(test==='alpha')v[2].alpha=.6;if(test==='edition')version='unrelated';if(test==='slot')slot='absent';if(test==='foreign-mask')dst[2].mask=b[1].id;
  const before=JSON.stringify(dst);let rejected=false;try{retint(dst,slot,src,v,version)}catch{rejected=true}
  ok(rejected&&JSON.stringify(dst)===before,'atomic refusal: '+test);
 }return n;
}
const read=p=>readFileSync(new URL("../"+p,import.meta.url),"utf8");
console.log("PASS",studioWiring(read),"entry/ownership checks and",studioPixels(),"model-free vector raster, cut and retake checks (not Metal)");
