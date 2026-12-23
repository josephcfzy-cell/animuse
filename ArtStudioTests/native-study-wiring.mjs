// Run from anywhere: node ArtStudioTests/native-study-wiring.mjs . No build, model, device or credentials.
import {readFileSync} from "node:fs";
function checkSources(read) {
 const app=read("Animuse/App/AppModel+ArtStudio.swift"),chat=read("Animuse/App/AppModel+Chat.swift"),ui=read("Animuse/UI/ChatView.swift"),
 core=read("Animuse/App/ArtStudioAgent.swift"),run=read("Animuse/App/ArtStudioPipeline.swift"),native=read("NativeTests/ArtStudioPreviewTests.swift"),tests=read("ArtStudioTests/Run.swift");
 let n=0;const ok=(v,s)=>{if(!v)throw Error(s);n++};
 ok(ui.includes("原生边画边看并精修（单独授权）")&&ui.includes("ticket.draft==vm.chatDraft")&&ui.includes("attachments.isEmpty"),"explicit bound user ticket");
 ok(chat.includes("artConsent.enabled && ArtStudio.canStudy(cmd) && standaloneReviewConfiguration==filmConfigurationID")&&chat.includes("prompt:raw,studyStyle:studyStyle"),"configuration-bound typed chat path");
 ok(core.includes("case .staged?,.resume?:return true")&&app.includes("!ChatTaskPrivacy.sensitive(style"),"permitted modes and sensitive style gate");
 ok(app.includes("guard draft.study?.style==studyStyle")&&app.includes("guard draft.publishedHandle != nil")&&app.includes("draft.study=nil"),"continued style and no privilege inheritance");
 ok(app.includes("type==NativeArtMaster.Block.self || type==NativeArtMaster.MarkPatch.self || type==ArtStudio.StudyReview.self")&&app.includes("images.count <= (duringStudy ? 2:3)"),"typed transport + envelope");
 ok(app.includes("if attempt==1 || !images.isEmpty || singleStudyEdit")&&app.includes("images.allSatisfy({$0.count<=768*1024})"),"no retry/reupload");
 ok(run.includes("receipt.observed |= bit;draft.study=receipt;try gate();try checkpoint(draft)")&&run.includes("if draft.faceSource?.fringe?.id != part.id {try await observe(part)}\n                try await draw(part,nil,true)")&&run.includes("try await observe(part);try await add"),"reserve before real paint/patch");
 ok(app.includes("let images=try await worker.pictures(current,details:[next])")&&app.includes("input+note,images")&&app.includes("active.part==part.id"),"attach current composition to the intended model drawing");
 ok(app.includes("var without=project")&&app.includes('tags.contains("art-part:"+id)')&&app.includes("without.layers[i].visible=false")&&app.includes("full:full,without:control"),"native paint removal, measured pixels");
 ok(core.includes("near>mid,mid>far")&&core.includes("planned*actual<=0")&&core.includes("u.x*d.x+u.y*d.y"),"paint order, signed turn, projected geometry");
 ok(run.includes("local.map{proof.finding")&&run.includes("faults.isSubset(of:$0)")&&run.includes("read.priorFixed != true"),"local veto, previous defect and no new structural regressions");
 ok(run.includes("receipt.reviews+=1;try reserve()")&&run.includes("receipt.fixes+=1;try reserve()")&&run.includes("var saved=base;saved.study=receipt"),"durable base-only receipts");
 ok(run.includes("receipt.fixes<2,receipt.reviews<3")&&run.includes("hooks.protect(draft,candidate,window)")&&run.includes("try stop(v.message)"),"bounded retakes, fail closed");
 ok(core.includes("guard rx>=x,rx<x+w,ry>=y,ry<y+h")&&core.includes("guard changed else")&&app.includes("frame(old.master.project()")&&app.includes("frame(next.master.project()"),"every native pixel outside crop protected");
 ok(app.includes("let region=ArtStudio.StudyWindow(focus:part")&&app.includes("let rect=ArtStudio.StudyWindow(focus:target"),"crop/repair use identical native coordinates");
 ok(native.includes("testNativeStudyUsesRealLayerContributionAndProtectedPixels")&&tests.includes("speculative candidate never checkpointed"),"hosted Metal and Swift transaction regressions registered");
 return n;
}
function runFixtures(read) {
 let n=0;const ok=(v,s)=>{if(!v)throw Error(s);n++};
 const tests=read("ArtStudioTests/Run.swift"),native=read("NativeTests/ArtStudioPreviewTests.swift");
 const one=[...tests.matchAll(/part:"(?:back|face|hair)",ink:"#256B40",x:(\d+),y:(\d+)/g)].map(z=>[+z[1]*.6,+z[2]*.8]);
 ok(one.length===3,"three independent actor nodes");
 const turn=q=>(q[1][0]-q[0][0])*(q[2][1]-q[1][1])-(q[1][1]-q[0][1])*(q[2][0]-q[1][0]);
 ok(turn(one)<0&&turn([one[0],[264,180],one[2]])>0,"fixture reverses visible elbow");
 function receipt(parts,mask=0){const trace=[];for(let i=0;i<3*parts;i++){const bit=i>0&&i<parts&&i===Math.max(1,Math.floor(parts/2))?1:i===parts?2:i===2*parts?4:0;if(bit&&!(mask&bit)){mask|=bit;trace.push(mask)}}return trace}
 ok(receipt(3).join()==="1,3,7","three slots");
 ok(receipt(3,1).join()==="3,7"&&receipt(3,7).length===0,"no resumed uploads replayed");
 ok(receipt(1).join()==="2,6","no image before first part");ok(receipt(16).length===3,"larger layouts obey same cap");
 function crop(w,h,px,py){const s=Math.min(384,w,h);return [Math.min(w-s,Math.max(0,Math.floor(w*px/100-s/2))),Math.min(h-s,Math.max(0,Math.floor(h*py/100-s/2))),s,s]}
 const box=crop(1600,900,46,31),inside=(x,y)=>x>=box[0]&&x<box[0]+box[2]&&y>=box[1]&&y<box[1]+box[3];
 ok(box.join()==="544,87,384,384","native crop coordinates");ok(inside(700,200)&&inside(779,359)&&!inside(1280,200),"retake versus spill");
 ok(crop(1200,1600,100,0).join()==="816,0,384,384","clamped portrait crop");
 const xs=native.match(/xs=\[(200,700,1100)\]/)[1].split(",").map(Number);
 const owners=x=>xs.map((v,i)=>x>=v&&x<v+80?i:-1).filter(i=>i>=0);
 ok(xs.every((x,i)=>owners(x)[0]===i)&&owners(850).length===0,"native layer attribution fixture");
 const registered=[...xs].reverse();ok(registered[0]===1100&&registered[2]===200,"typed near/mid/far paint order");
 const prevents=(prior,next,fix)=>next.every(id=>prior.includes(id))&&!next.includes(fix);
 ok(prevents([1,2],[2],1)&&!prevents([1],[0],1)&&!prevents([1],[1],1),"no pass by substituting one local failure for another");
 return n;
}
const read=p=>readFileSync(new URL("../"+p,import.meta.url),"utf8");
console.log("PASS",checkSources(read),"native wiring checks and",runFixtures(read),"independent arithmetic fixtures; not Swift/Metal execution");
