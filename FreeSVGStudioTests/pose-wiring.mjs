// No model, build, device or network required.
import {readFileSync} from "node:fs";
function checkPoseSources(read) {
 let n=0;const ok=(v,m)=>{if(!v)throw Error(m);n++};
 const s=read("Animuse/App/FreeSVGStudio.swift"),a=read("Animuse/App/AppModel+FreeSVG.swift"),j=read("Animuse/App/FreeSVGJob.swift"),
 t=read("Animuse/App/ArtStudioTurn.swift"),v=read("Animuse/App/AppModel+ArtStudio.swift"),ui=read("Animuse/UI/ChatView.swift");
 ok(ui.includes("准备复杂姿势原画")&&s.includes("SVG复杂姿势原画："),"explicit complex pose menu and command");
 ok(a.includes("if complex && $0.figure?.pose==nil")&&a.includes("if !complex && $0.figure?.pose != nil"),"required opt-in plan; ordinary mode unchanged");
 ok(s.includes('case .start?,.figure?,.complexPose?,.resume?')&&a.includes("guard studyStyle != nil,visual"),"existing consent binding");
 ok(s.includes('("other-elbow","other-wrist")')&&s.includes('("other-knee","other-ankle")')&&s.includes('("hip","other-hip")'),"bilateral geometry and inter-side baseline");
 ok(s.includes("ri<fi")&&s.includes("owners.count+pairs.count<=6"),"ordered painter roles, <=6 controls");
 ok(s.includes("full:minusFront,without:minusBoth")&&s.includes("full:full,without:minusRear")&&s.includes("full[i+3]>=246"),"four counterfactuals, no positive from unrelated pigment alone");
 ok(a.includes("master.project(omitting:mark.group,andOmitting:cover.front)")&&s.includes("g.id != second"),"actual double-removal renderer path");
 ok(a.includes('case .missingRear:')&&a.includes('case .missingCover:')&&a.includes('role:"cover-"+mark.role'),"correct repair owner selected");
 ok(a.includes("allowHiddenChange:underlay != nil")&&a.includes("S.checkLocalPixels(prior.source,revealed")&&j.includes("guard changed || !requireChange"),"invisible edits need positive bounded reveal");
 ok(s.includes('pose.pitchFault(hits')&&s.includes('margin:1.18')&&s.includes('margin:1.08'),"explicit projected scale and measured pitch cue");
 ok(v.includes("badge=try? ArtTurn.measureBadge(stack")&&v.includes("layout.badgeLock=true")&&v.includes("guard $0.badgeLock==nil"),"source lock cannot be self-certified by provider");
 ok(t.includes("measureBadge(other,coat:layout.coat)")&&t.includes("original.agrees(current)")&&t.includes("layout.badgeLock==true"),"independent target vs canonical");
 ok(t.includes("layer.id==coat && !marker.near(color)")&&t.includes("x*b.x>0")&&t.includes("Double(intersection)/Double(union)>=0.46"),"real underlying garment, side and shape");
 ok(v.includes("本次未核验非对称身份标记")&&ui.includes("带单侧衣装标记"),"honest fallback and source authoring");
 ok(read("FreeSVGStudioTests/StudyCases.swift").includes("unrelated red background passed")&&read("ArtStudioTests/Turns.swift").includes("layout:protectedLayout,master:opposite"),"Swift behavioral regression paths registered");
 return n;
}
function replayPoseFixtures(read) {
 // A separate pixel oracle for the exact fixture coordinates, not execution of the Swift/Metal path.
 const s=read("FreeSVGStudioTests/StudyCases.swift"),t=read("ArtStudioTests/Turns.swift");
 let n=0;function ok(v,m){if(!v)throw Error(m);n++}
 const frame=(val=0)=>Array.from({length:100*100},()=>val);
 const signed=frame(),covered=frame(),empty=frame();
 function fill(dst,l,r,val){for(let y=l;y<=r;y++)for(let x=l;x<=r;x++)dst[y*100+x]=val}
 const coords=[...s.matchAll(/for y in (\d+)\.\.\.(\d+) \{for x in \d+\.\.\.\d+ \{let i=\(y\*w\+x\)\*4;(hiddenRear|frontBlue)\[i/g)].map(v=>[+v[1],+v[2],v[3]]);
 ok(coords.length===2,"fixture paint rectangles found");
 for(const [l,r,id] of coords)fill(id==="hiddenRear"?signed:covered,l,r,id==="hiddenRear"?1:2)
 function witness(F,U,O,B){let rear=0,leak=0,cover=0;for(let y=48;y<=52;y++)for(let x=48;x<=52;x++){const i=y*100+x;if(O[i]===1&&B[i]!==1){rear++;if(F[i]===2&&U[i]===F[i]&&F[i]!==O[i])cover++}if(F[i]===1&&U[i]!==F[i])leak++}return !rear?"noRear":leak||cover<2?"noCover":"pass"}
 ok(witness(covered,covered,signed,empty)==="pass","real rear paint occluded");
 ok(witness(covered,covered,empty,empty)==="noRear","no underpaint");
 ok(witness(covered,covered,signed,signed)==="noRear","wrong owner when revealed");
 ok(witness(signed,empty,signed,empty)==="noCover","leaking limb");
 const pts=Object.fromEntries([...s.matchAll(/mark\("((?:upper|lower)-[ab])",(\d+),(\d+)\)/g)].map(v=>[v[1],[+v[2],+v[3]]]));
 const scale=name=>Math.hypot((pts[name+"-a"][0]-pts[name+"-b"][0])*.75,pts[name+"-a"][1]-pts[name+"-b"][1]);
 ok(scale("upper")>=1.18*scale("lower")&&pts["upper-a"][1]<pts["lower-a"][1],"planned high-angle cue");
 ok(!(scale("lower")>=1.08*scale("upper")),"wrong pitch rejected");
 const xy=name=>{const z=t.match(new RegExp("let "+name+'="M (\\d+) (\\d+) L (\\d+) \\d+ L \\d+ (\\d+)'));return [(+z[1]+ +z[3])/2,(+z[2]+ +z[4])/2]};
 const src=xy("badgeFront"),dst=xy("badgeQuarter");
 ok(src[0]<505&&dst[0]<495,"true badge stays on source/target coat side");
 ok(Math.abs((src[1]-462)/438-(dst[1]-462)/438)<.18,"same relative height");
 const wrong=t.match(/let opposite=try marked\(qc,"M (\d+) \d+ L (\d+)/);
 ok((+wrong[1]+ +wrong[2])/2>495,"mirrored badge crosses garment midline");
 return n;
}
const read=p=>readFileSync(new URL("../"+p,import.meta.url),"utf8");
console.log("PASS",checkPoseSources(read),"source checks;",replayPoseFixtures(read),"independent fixture checks (not Swift execution)");
