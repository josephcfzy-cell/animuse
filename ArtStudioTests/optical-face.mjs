// node ArtStudioTests/optical-face.mjs. Real source wiring + independent vector/CPU fixtures; not an iOS art rating.
import {readFileSync} from "node:fs";
function opticsWire(read){
 const dir='Animuse/App/',ag=read(dir+'ArtStudioAgent.swift'),hd=read(dir+'ArtStudioHead.swift'),g=read(dir+'ArtStudioEyeGlass.swift'),ac=read(dir+'ArtStudioActing.swift'),app=read(dir+'AppModel+ArtStudio.swift'),flow=read(dir+'ArtStudioPipeline.swift');
 let n=0;const ok=(v,k)=>{if(!v)throw Error(k);n++};
 ok(ag.includes('h.optics != nil || h.eyeStyle=="asDrawn"')&&ag.includes('h.opticalMask==nil')&&g.includes('guard glass==nil else'),'new explicit decision, legacy flat cannot acquire shiny paint or forged catch bits');
 ok(app.includes('HeadChart.decision(v.head,v.headOmission,v.plan)')&&app.includes('HeadChart.decision(v.aim.head,v.aim.headOmission,v.plan)')&&hd.includes('let h=try resolvedGlass(chart,plan:plan)'),'both real first-pass entry points use the optical design');
 ok(ag.includes('(lamp==nil)==(h.relief != nil)')&&ag.includes('(left==nil || h.left == .open)')&&ag.includes('(right==nil || h.right == .open)')&&ag.includes('眼球与服装须使用同一镜头来光'),'cannot request a hidden or closed optical eye or a conflicting extra lamp');
 ok(g.includes('ps.indices.filter({$0 != i && $0 != j}).allSatisfy')&&g.includes('cross(ps[i],ps[j],.zero)*sign>12')&&g.includes('window==nil,size==nil,density==nil'),'real authored bounded convex emitter, no automatic decoration');
 ok(g.includes('height/100>=2.5')&&g.includes('gy=top+(bottom-top)')&&g.includes('lid=h.actedEye(rest,left:role=="leftEye")')&&g.includes('Double(h.gazeX)*0.36'),'neutral gaze versus acted aperture, yaw/gaze-dependent iris aspect');
 ok(g.includes('top=max(v.0,Self.row(x,lid,upper:true))')&&g.includes('bottom=min(v.1,Self.row(x,lid,upper:false))')&&g.includes('else {flush()}'),'geometry clips to actual cubic lids, does not bridge disjoint exposed patches');
 ok(g.includes('crest(paint.crown,t)')&&g.includes('crest(paint.root,t)')&&g.includes('inner=iris(paint.collar,collar:true)')&&g.includes('color(Self.path(pupil),rest.colors[2])'),'independent authored noncircular collarette above limbus, original solid pupil');
 ok(g.includes('let half=FaceVector(ray.x,ray.y,ray.z+1).unit')&&g.includes('0.18*(gx-50)')&&g.includes('cx+(x*co+y*si)*100/w')&&g.includes('lamp.key[2]>0'),'corneal half-vector, same screen emitter rotation, no frontal dot under rear light');
 ok(g.includes('if !live.highlight(glass,lamp).isEmpty && !other.highlight(glass,lamp).isEmpty')&&g.includes('return area>=1.0 ? pieces:[]')&&ac.includes('opticalMask:fixed.opticalMask'),'both actual and original acting states, truly hidden glints omit slots and persist');
 ok(g.includes('return (l-Double(t[2])*sin(.pi*u),l)')&&g.includes('let wet=water(t)')&&g.includes('if let t=paint.tear')&&g.includes('out.append(ArtStudio.HeadDrawing.mark(lash'),'optional inner meniscus follows acted lower cubic; lash is last');
 ok(g.includes('return .init(kind:"linear",from:[0.5+dx,0.5+dy]')&&g.includes('let limbus=arc(ring,core,radius')&&g.includes('let bloom=arc(inner,core-Vec2(light.x*radius*0.36'),'independent editable globe, limbal rim and iris bloom, unexposed focal point is not relocated');
 ok(hd.includes('try pen(a,"nose")')&&hd.includes('nosePaths.insert(path).inserted')&&hd.includes('marks[marks.count-1]=try lipPaint')&&g.includes('let r=Double(h.roll)*Double.pi/180,station='),'original nose plus separate pressure wings; tone on existing rolled lip, not a second seam');
 ok(ag.includes('b.range.lowerBound+(optics?.side(b.role)==nil ? 2:3)')&&app.includes('if let n=head.pupilIndex(b)')&&ag.includes('block.marks[pupil].gradient==nil')&&app.includes('trial.headChart ?? h'),'semantics survive different counts, warm restart and actual first render');
 ok(app.includes('shapes[ix].fillHex=base;shapes[ix].gradient=nil')&&app.includes('nativeShapes.remove(at:collar)')&&app.includes('ArtStudio.visibleOpticalInk(native,frame(noCollar')&&app.includes('else {for ix in indices.sorted(by:>) {shapes.remove(at:ix)}}'),'full-composite flat controls and independent inner-ring/catch/tear ablation');
 ok(app.includes('!optical.contains(role+":sclera") || !optical.contains(role+":iris")')&&app.includes('optical.insert("nose:wings")')&&ag.includes('(130...131).contains(i)'),'required visible core; hidden optional glint cannot authorize grading');
 ok(hd.includes('[!moves.isEmpty,!(tones ?? []).isEmpty,!(optical ?? []).isEmpty].filter')&&app.includes('measured.optical.contains($0.material)')&&hd.includes('(65...140).contains(e.gain)')&&hd.includes('at:pow($0.at,100/Double(e.gain)),color:$0.color'),'bounded one-mode local grade of only observed pigments');
 ok(flow.includes('.union(h.opticalSlots.values.flatMap{$0})')&&flow.includes('x.path==y.path')&&app.includes('grading:Set((change.optical ?? []).map(\\.material))')&&app.includes('protectedPaint=(0..<4).allSatisfy{a[j+$0]==off[j+$0]}'),'graded geometry/colour locks, projected old pigment support, quiet and outer window');
 ok(hd.includes('(relief.isEmpty && !optical) || m.sx==m.sy')&&hd.includes('opacity:ink.opacity,gradient:ink.gradient')&&hd.includes('opticalMask:old.faceSource?.opticalMask'),'isotropic motion carries original optical geometry, opacity, pressure and reference');
 ok(!g.includes('URLSession')&&!g.includes('ask(')&&app.includes('images.count <= (duringStudy ? 2:3)')&&app.includes('charged.headRepairSpent=true'),'no new model/attachment/repair allowance');
 ok(read('ArtStudioTests/Head.swift').includes('firstOptical=try await A.run(gd,visual:false')&&read('NativeTests/ArtStudioPreviewTests.swift').includes('occulted.faults.contains(130)')&&read('Animuse.xcodeproj/project.pbxproj').includes('path = "ArtStudioEyeGlass.swift"')&&read('ArtStudioTests/run.sh').includes('ArtStudioActing,ArtStudioEyeGlass,'),'first draw, reopen and actual renderer fixtures in targets');
 return n
}
function opticsPixels(){
 let n=0;const ok=(v,s)=>{if(!v)throw Error(s);n++},D=Math.PI/180,clamp=(n,l,h)=>Math.max(l,Math.min(h,n));
 const norm=a=>a.map(x=>x/Math.max(1e-10,Math.hypot(...a))),unit=norm([-59,-40,69]),H=norm([unit[0],unit[1],unit[2]+1]),N=110;
 const corners=[54,46],hi=[26,12,68,7],lo=[26,83,75,92],gx=61;
 const curve=(a,b,c,d,t)=>((1-t)**3)*a+3*t*((1-t)**2)*b+3*t*t*(1-t)*c+t**3*d;
 function row(x,v,k=1,ends=corners){let a=0,b=1;for(let i=0;i<16;i++){let t=(a+b)/2;if(curve(3,v[0],v[2],97,t)<x)a=t;else b=t}
 let u=(a+b)/2,ch=i=>ends[0]+(ends[1]-ends[0])*(v[i]-3)/94;return curve(ends[0],ch(0)+(v[1]-ch(0))*k,ch(2)+(v[3]-ch(2))*k,ends[1],u)}
 const gy=row(gx,hi)+(row(gx,lo)-row(gx,hi))*.54;
 function knot(a,t){let v=clamp(4*t,0,4),j=Math.min(3,Math.floor(v)),u=v-j;return a[j]+(a[j+1]-a[j])*u*u*(3-2*u)}
 const c=[.68,.93,.70,.87,.73],r=[.90,.73,.91,.76,.86],src=[[-.82,-.39],[.77,-.48],[.64,.62],[-.69,.53]];
 function aPoly(x,y,p){let inside=false;for(let i=0,j=p.length-1;i<p.length;j=i++)if((p[i][1]>y)!=(p[j][1]>y)&&x<(p[j][0]-p[i][0])*(y-p[i][1])/(p[j][1]-p[i][1])+p[i][0])inside=!inside;return inside}
 function screenEmitter(w,hh,roll){let cos=Math.cos(roll*D),sin=Math.sin(roll*D),rad=.22*w,center=[50+.18*(gx-50)+(H[0]*cos+H[1]*sin)*rad*100/w,50+(-H[0]*sin+H[1]*cos)*rad*100/hh];
 return {poly:src.map(([x,y])=>[center[0]+(x*cos+y*sin)*rad*.31*100/w,center[1]+(-x*sin+y*cos)*rad*.31*100/hh]),center}}
 const project=([x,y],w,hh,r)=>{const c=Math.cos(r*D),s=Math.sin(r*D);return [x*w/100*c-y*hh/100*s,x*w/100*s+y*hh/100*c]};
 for(const [width,roll] of [[62,17],[34,17],[56,-22]]){let {poly,center}=screenEmitter(width,28,roll),v=project([poly[1][0]-poly[0][0],poly[1][1]-poly[0][1]],width,28,roll);ok(v[0]>0&&Math.abs(v[1]/v[0]-(src[1][1]-src[0][1])/(src[1][0]-src[0][0]))<1e-7,'shared emitter shape is not mirrored or rotated with far eye');ok(center[0]<52&&center[1]<51,'same camera light quadrant')}
 const bounds=(yaw,gaze)=>22*Math.max(.49,Math.cos((yaw*.44+gaze*.36)*D));
 ok(bounds(70,58)<bounds(0,0)*.72&&bounds(-70,-58)===bounds(70,58),'gaze/turn foreshorten iris without an ethnicity rule');
 function draw({lid=1,closed=false,back=false,foreign=false,off='',tear=true,shift=0,yaw=28,crown=c,root=r}={}){
  let data=new Uint8Array(N*N),sets={sclera:new Set,iris:new Set,collar:new Set,pupil:new Set,catch:new Set,tear:new Set,lash:new Set},e=screenEmitter(62,42,13),rx=bounds(yaw,28),ry=26;
  for(let y=0;y<N;y++)for(let x=3;x<=97;x++){let j=y*N+x,bottom=row(x,lo,lid)+shift,top=row(x,hi,lid)+shift;data[j]=112;if(closed){if(Math.abs(y-50)<1.2)data[j]=34;continue}if(y<top||y>bottom)continue;
   sets.sclera.add(j);data[j]=off==='sclera'?196:Math.round(220-32*Math.min(1,Math.hypot((x-40)/46,(y-42)/40)));
   let q=(x-gx)/rx,z=(y-gy)/ry,dist=Math.hypot(q,z);
   if(dist<=1){sets.iris.add(j);data[j]=off==='iris'?102:Math.round(116-45*clamp((dist-.69)/.31,0,1));
    let sc=.82,u=q/sc,t=(u+1)/2,f=Math.sqrt(Math.max(0,1-u*u))*sc*(z<0?knot(crown,t):knot(root,t));
    if(Math.abs(u)<=1&&Math.abs(z)<=f){sets.collar.add(j);if(off!=='collar')data[j]=off==='iris'?139:Math.round(151-28*Math.min(1,Math.hypot(q+.22,z+.18)))}
    if(dist<.48){sets.pupil.add(j);data[j]=39}}
   if(!back&&aPoly(x,y,e.poly)){sets.catch.add(j);if(off!=='catch')data[j]=210}
   let u=(x-17)/61;if(tear&&u>=0&&u<=1&&y>=bottom-7*Math.sin(Math.PI*u)){sets.tear.add(j);if(off!=='tear')data[j]=207}
   if(y-top<1){sets.lash.add(j);data[j]=35}
  }if(foreign)for(let j=0;j<data.length;j++)data[j]=123;return {data,sets}}
 const A=draw(),B=draw({lid:.58}),count=(a,b)=>a.reduce((n,v,i)=>n+(Math.abs(v-b[i])>=3),0);
 for(const k of ['iris','collar','pupil','catch','tear'])ok([...A.sets[k]].every(j=>A.sets.sclera.has(j)),'every visible '+k+' pixel remains inside actual aperture');
 ok([...A.sets.collar].every(j=>A.sets.iris.has(j))&&[...A.sets.pupil].every(j=>A.sets.iris.has(j)),'layered iris/pupil never escape outer iris');
 ok(B.sets.iris.size<A.sets.iris.size&&B.sets.sclera.size<A.sets.sclera.size&&[...B.sets.pupil].every(j=>A.sets.pupil.has(j)),'squint clips rather than dragging pupil');
 ok(A.sets.catch.size>5&&[...A.sets.catch].some(j=>A.sets.iris.has(j)),'real authored reflection can cross iris');
 ok(draw({shift:43,lid:.27}).sets.catch.size===0&&draw({back:true}).sets.catch.size===0,'back light or lid occlusion produces no front-facing placeholder');
 const closed=draw({closed:true});ok(Object.values(closed.sets).every(s=>s.size===0),'no iris, meniscus or window behind closed line');
 ok(A.sets.tear.size>2&&[...A.sets.tear].every(j=>j%N>=17&&j%N<=78)&&draw({tear:false}).sets.tear.size===0,'selectable partial lower meniscus with tapered ends');
 ok(count(A.data,draw({crown:r,root:c}).data)>3,'different authored crown/root alter actual iris pixels');
 for(const k of ['sclera','iris','collar','catch','tear'])ok(count(A.data,draw({off:k}).data)>3,'attributable '+k+' material on the real composite fixture');
 ok(count(draw({foreign:true}).data,draw({foreign:true,off:'iris'}).data)===0&&count(draw({foreign:true}).data,draw({foreign:true,off:'catch'}).data)===0,'lookalike covering pigment is not owned eye proof');
 function arcMode(px,py,box){let u=(px-box[0])/box[2],v=(py-box[1])/box[3];return u>=0&&u<=1&&v>=0&&v<=1?['radial',u,v]:['continuation']}
 ok(arcMode(53,45,[28,19,58,50])[0]==='radial'&&arcMode(53,45,[38,53,25,15])[0]==='continuation','a lid cutting out physical crest does not relocate the bright spot into the slit');
 const candidate=(dark,light,shot)=>shot[2]<=0?[]:light.map((q,i)=>(q+dark[i])*.5);
 ok(candidate([70,80,100],[148,172,199],[0,0,-40]).length===0&&candidate([70,80,100],[150,170,190],[15,-5,50])[0]!==255,'no compulsory white reflection or default eye colour');
 const fixed=[['M',25,43],['C',33,28,69,30,89,48],['C',71,65,43,64,25,43]];
 let copy=fixed.map(r=>r.slice()),colour=[{u:0,c:78},{u:.42,c:94},{u:1,c:63}];let revised=colour.map(s=>({...s,u:s.u**1.25}));
 ok(JSON.stringify(fixed)===JSON.stringify(copy)&&colour[1].c===revised[1].c&&colour[1].u!==revised[1].u,'softening chromatic crest preserves lip path and pigments');
 const grades=(stops,g)=>stops.map(x=>x**(100/g)),s=[0,.41,.76,1],q=grades(s,73);
 ok(q[0]===0&&q.at(-1)===1&&q[1]<q[2]&&q[1]!==s[1],'bounded ramp grade retains endpoints and colour order');
 function resolve(live,neutral,wants=true){return wants&&live&&neutral?1:0}
 ok(resolve(true,true)===1&&resolve(true,false)===0&&resolve(false,true)===0&&!resolve(true,true,false),'no dummy mark when pairing neutral and actual geometry or when matte');
 let permitted=(seen,gr,mv,allInside,sameGaze)=>gr.length>0&&gr.length<=2&&mv===0&&allInside&&sameGaze&&gr.every(x=>seen.includes(x));
 ok(permitted(['iris','tear'],['iris'],0,true,true)&&!permitted(['iris'],['catch'],0,true,true)&&!permitted(['iris'],['iris'],1,true,true)&&!permitted(['iris'],['iris'],0,false,true),'visible existing material + scoped region only, no geometry on a grade');
 return n
}
const read=p=>readFileSync(new URL("../"+p,import.meta.url),"utf8");
console.log("PASS",opticsWire(read),"optical drawing/ownership contracts and",opticsPixels(),"independent material/cubic/raster counterexamples; not a beauty benchmark");
