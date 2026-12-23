// No compile, model, device, or network. Verify cross-file feature wiring; not a Swift behavioral test.
import {readFileSync} from "node:fs";
function checkStudyWiring(read) {
  const app=read("Animuse/App/AppModel+FreeSVG.swift"), route=read("Animuse/App/AppModel+Chat.swift"),
    ui=read("Animuse/UI/ChatView.swift"), job=read("Animuse/App/FreeSVGJob.swift"), studio=read("Animuse/App/FreeSVGStudio.swift");
  let passed=0;
  function ok(test,label){if(!test)throw Error(label);passed++}
  function span(file,start,end){const a=file.indexOf(start),b=file.indexOf(end,a+start.length);if(a<0||b<0)throw Error(start);return file.slice(a,b)}
  ok(ui.includes('Button("边画边看并精修（单独授权）")') && ui.includes('studyStyle:storedStudyStyle(id)'),"distinct menu permission");
  ok(ui.includes('ticket.draft==vm.chatDraft,ticket.configuration==vm.filmConfigurationID') && ui.includes('ticket.session==vm.activeChatSessionID,ticket.document==vm.documentEpoch'),"ticket bound to original input");
  ok(ui.includes('studyStyle:ticket.studyStyle') && route.includes('artConsent.enabled && FreeSVGStudio.canStudy(artConsent.story) && standaloneReviewConfiguration==filmConfigurationID'),"receipt reaches literal route");
  ok(route.includes('runFreeSVG(cmd,visual:artConsent.enabled,prompt:raw,studyStyle:studyStyle)'),"permission forwarded only to SVG");
  ok(app.includes('guard (job.study != nil) == (studyStyle != nil)') && app.includes('!ChatTaskPrivacy.sensitive(style'),"no study upgrade or unguarded project text");
  ok(app.includes('if i==1 || !pictures.isEmpty') && app.includes('studyStyle != nil && visual && (type==S.Group.self || type==S.Finding.self)'),"no image retries / typed image destinations");
  const render=span(app,"private func studyPixels","/// Always the project");
  ok(render.includes("master.project()") && !/AppModel\.project|PHAsset|attachment|URLSession/.test(render),"render solely from staged original");
  ok(render.includes("min(384,r-l)") && render.includes("crop.count<=768*1024"),"bounded native crop");
  ok(studio.includes("w*h<=400_000") && studio.includes("plan.direction"),"locked plan and bounded retouch rectangle");
  ok(job.includes("guard authorized,var ledger=job.study") && job.includes("guard job.study==nil,job.reserve==nil"),"legacy review cannot authorize study");
  ok(job.includes("ledger.observations+=1;try save()") && job.includes("ledger.inspections+=1;try save()") && job.includes("ledger.fixes+=1;try save()"),"reserve persisted budgets before requests");
  ok(job.indexOf("try await verifyLocal(candidate,next,window)") < job.indexOf("previous=review;candidate=next") && job.includes("guard x>=l,x<r,y>=t,y<b"),"local compare before candidate promotion");
  ok(job.includes("if review.ready {job.master=candidate;job.reviewed=true;try save()") && job.includes("review.resolvedPrevious != true"),"only globally rechecked candidate becomes master");
  ok(read("FreeSVGStudioTests/run.sh").includes("StudyCases") && read("FreeSVGStudioTests/Run.swift").includes("await studyCases()"),"Swift behavioral suite registered");
  return passed;
}
console.log("PASS",checkStudyWiring(path=>readFileSync(new URL("../"+path,import.meta.url),"utf8")),"study source wiring checks");
