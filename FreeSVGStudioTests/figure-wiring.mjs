// Static source wiring only: no build, network, model, or image claim.
import {readFileSync} from "node:fs";
function validateFigureWiring(read) {
 const s=read("Animuse/App/FreeSVGStudio.swift"),a=read("Animuse/App/AppModel+FreeSVG.swift"),
 j=read("Animuse/App/FreeSVGJob.swift"),t=read("Animuse/App/ArtStudioTurn.swift"),u=read("Animuse/UI/ChatView.swift"),
 native=read("Animuse/App/AppModel+ArtStudio.swift"),agent=read("Animuse/App/ArtStudioAgent.swift");
 let n=0;function ok(b,m){if(!b)throw Error(m);n++}
 ok(s.includes("figure(String)")&&s.includes("SVG人物结构原画：")&&u.includes("准备人物结构原画指令"),"explicit composer route");
 ok(a.includes("guard studyStyle != nil,visual")&&a.includes("if structured && $0.figure==nil"),"consent and required plan before drawing");
 ok(s.includes("try figure?.validate(parts:groups")&&s.includes("Set(marks.map(\\.role))==require"),"validate actual guide roles");
 ok(s.includes('("elbow","wrist")')&&s.includes('("ankle","toe")')&&s.includes('("nose","chin")'),"projected chains cover head, hand and foot");
 ok(s.includes("figure.description(for:target.id)")&&a.includes("studyFigureFault(m)"),"locked plan reaches artist and critic");
 const measure=a.slice(a.indexOf("func studyFigureFault"),a.indexOf("func studyCompare"));
 ok(measure.includes("w=600,h=800")&&measure.includes("master.project(omitting:id)")&&!/URLSession|reviewPNGs|ChatInput/.test(measure),"local bounded group-removal control");
 ok(s.includes("&& g.id != omitting")&&s.includes("abs(Int(full[i+$0])-Int(without[i+$0]))>=14"),"actual contributing group required");
 ok(s.includes("dr*dr+dg*dg+db*db<=44*44")&&s.includes("guard edge else")&&s.includes("matches>=2"),"colour and contrast, not merely nonempty image");
 ok(a.includes("S.Finding.enforcing(fault,on:review,previous:previous)")&&j.includes("group:m.group,note:fault.reason,window:m.repairWindow"),"local veto scoped to actual group/ROI");
 ok(j.includes("previous?.structureRole==m.role ? false")&&j.includes("verifyLocal(candidate,next,window)"),"failed repair rolls back and no spill");
 ok(a.includes("fork(asOrdinaryRevision:true)")&&j.includes("job.master.plan.figure==nil || job.study != nil"),"ordinary retouch cannot inherit verified status");
 ok(u.includes("ArtTurn.Angle.allCases.filter")&&!agent.includes("to != .quarter")&&native.includes("ArtTurn.Quarter.contract"),"quarter target genuinely selectable and planned");
 ok(t.includes("try q.verify(other,head:layout.head)")&&t.includes("try !visible(a-d*beyond")&&t.includes("guard edge else"),"visible eye-span boundaries and nose edge");
 ok(read("ArtStudioTests/Turns.swift").includes("target:.quarter,layout:qLayout,master:rebuilt")&&read("FreeSVGStudioTests/StudyCases.swift").includes("native evidence vetoes"),"regression cases registered");
 return n;
}
console.log("PASS",validateFigureWiring(p=>readFileSync(new URL("../"+p,import.meta.url),"utf8")),"figure source wiring checks");

function replayFigureFixture(read) {
  // Independent arithmetic sanity check on the actual uncompiled Swift regression
  // fixture. This is deliberately not a substitute for executing its Swift and Metal paths.
  const t=read("ArtStudioTests/Turns.swift"),s=read("FreeSVGStudioTests/StudyCases.swift");
  const path=t.match(/let ink=try art\("gaze",eyeInk,"([^"]+)"\)/)[1],
    rects=Array.from(path.matchAll(/M (\d+) (\d+) L (\d+) \d+ L \d+ (\d+) L \d+ \d+ Z/g),v=>v.slice(1).map(Number)),
    span=Array.from(t.matchAll(/ink:eyeInk,x0:(\d+),y0:(\d+),x1:(\d+),y1:(\d+)/g),v=>v.slice(1).map(Number));
  let n=0;function ok(v,m){if(!v)throw Error(m);n++}
  function ink(x,y){return rects.some(([l,t,r,b])=>l<=x&&x<=r&&t<=y&&y<=b)}
  ok(span.length===2&&rects.length===3,"parsed actual quarter fixture");
  const widths=[];
  for(const [x,y,X,Y] of span) {
    const dx=X-x,dy=Y-y,len=Math.hypot(dx,dy);widths.push(len);
    ok([0,.25,.5,.75,1].every(f=>ink(x+dx*f,y+dy*f)),"visible eye transect");
    const beyond=Math.max(2/len,.15);ok(!ink(x-dx*beyond,y-dy*beyond)&&!ink(X+dx*beyond,Y+dy*beyond),"both ends bounded");
  }
  ok(widths[0]/widths[1]>=1.1&&widths[0]/widths[1]<=2.8,"near/far foreshortening");
  const [x,y]=t.match(/noseX:(\d+),noseY:(\d+)/).slice(1).map(Number);
  ok(ink(x,y)&&!ink(x+5,y),"contrasting nose, not blank cheek");
  const body=Object.fromEntries(Array.from(s.matchAll(/mark\("([^"]+)",(\d+),(\d+)\)/g),m=>[m[1],[Math.floor(+m[2]*.6),Math.floor(+m[3]*.8)]]));
  const wrong=s.match(/fullHits\["elbow"\] = \.init\(x:(\d+),y:(\d+)\)/).slice(1).map(Number),
    bend=(a,b,c)=>(b[0]-a[0])*(c[1]-b[1])-(b[1]-a[1])*(c[0]-b[0]);
  ok(bend(body.shoulder,body.elbow,body.wrist)*bend(body.shoulder,wrong,body.wrist)<0,"bad pose fixture reverses projected elbow");
  return n;
}
console.log("PASS",replayFigureFixture(p=>readFileSync(new URL("../"+p,import.meta.url),"utf8")),"fixture oracle checks, not actual Swift execution");
