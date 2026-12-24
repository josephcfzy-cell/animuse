"""Source-only invariants for draft editing and visual repair. No Apple runtime."""
from pathlib import Path
import re

app = Path(__file__).resolve().parents[1] / "Animuse"
chat = (app / "UI/ChatView.swift").read_text()
director = (app / "UI/DirectorSheet.swift").read_text()
movie = (app / "App/AppModel+FilmAgent.swift").read_text()
service = (app / "App/ProductionAgent.swift").read_text()
story = (app / "App/FilmAgentStory.swift").read_text()


def between(code, start, end):
    return code.split(start, 1)[1].split(end, 1)[0]


sheet = between(chat, "private struct NovelWorkbenchSheet:", "private struct FilmVoiceReviewSheet:")
assert sheet.count("vm.chatDraft = ") == 1
assert "guard canWrite else" in between(sheet, "private func writeBack()", "vm.chatDraft = FilmAgentStory.addingProductionControl")
for required in ("vm.activeChatSessionID != snapshot.session", "vm.documentEpoch != snapshot.document",
                 "vm.chatDraft != snapshot.draft", "text == parsedText", "scenePhase == .active",
                 "NovelEditPlan(text)", "NovelEditPlan.suggestingCuts(in:text)"):
    assert required in sheet, required
for forbidden in ("sendFromComposer(", "sendChat(", "runConversationFilm(", "DirectorService(",
                  "createDocument(", "URLSession", "UserDefaults", "vm.project ="):
    assert forbidden not in sheet, forbidden
assert "static func suggestingCuts" in story
assert "original.cloudVoice == proposed.cloudVoice" in story
assert "original.visualReview == proposed.visualReview" in story
assert "original.localOnly == proposed.localOnly" in story
assert "original.preview == proposed.preview" in story
assert "checkedLength(DirectorRequest(brief:raw," in movie
for source in (movie, director):
    assert "original:revisedSources[i]" in source
    assert "DirectorVisualReview.summary(second)" in source
    assert source.index("repairVisualAssets(") < source.index("original:revisedSources[i]")
redraw = between(service, "func redrawOriginalActor(", "\n}\n")
assert "case .drawing(let parts) = original" in redraw
assert "DirectorIdentityAnchor(parts:parts)" in redraw
assert "anchor.validate(parts)" in redraw
assert redraw.count("try validateParts(") == 2
assert "anchor.prompt" in redraw
assert not re.search(r"\b(brief|reviewPNGs|project|chatDraft)\b", redraw)

# The kept cast is the user's switch and nothing else. Only the rule text
# reaches the request, the answer is compared with the approved board before
# anything is replaced, and going back to the first step drops the switch.
def ordered(section, *needles):
    start = 0
    for needle in needles:
        pos = section.find(needle, start)
        assert pos != -1, f"missing or out of order: {needle}"
        start = pos + len(needle)


lock = between(director, "struct DirectorCastLock {", "@MainActor\nstruct DirectorSheet")
assert "board.cast == original.cast" in lock
assert "board.sharedArtDirection == original.sharedArtDirection" in lock
assert "board.requirePerformanceArt(i,parts:parts,trial:trial)" in lock
assert "DirectorStage.requireHandshakeArm(true,in:parts)" in lock
assert "DirectorDrawing.requireArm(board.needsTimedArm(i),in:parts)" in lock
assert "where branches[i] == nil" in lock, "imported material is not original artwork"
rule = between(lock, 'static let instruction = "', '"\n')
assert "previous board's cast array unchanged" in rule
assert "$" not in rule and ".design" not in rule, "the rule text never interpolates the draft"
ordered(director, "@State private var keepCast = false", 'Toggle("重新分镜时保留选角",isOn:$keepCast)',
        "private func plan()", "DirectorCastLock(board:board,drawings:drawings,branches:branches)",
        "client.reviewedBoard(system:instruction,input:input,brief:visualBrief",
        "try lock?.validate(checked,trial:DirectorStage.SupportTrial(cuts:checked.cuts(seconds),brief:visualBrief))", "try client.authorize?()", "board = response",
        "branches = lock?.branches ?? [:]")
assert "if lock != nil { instruction += DirectorCastLock.instruction }" in director
assert "failure = nil; keepCast = false }" in director
# A re-plan request still encodes only the required names, the previous board
# and the revision: never the artwork or the chosen imported material.
plan = between(director, "private func plan()", "private func render()")
encoded = re.findall(r"JSONEncoder\(\)\.encode\((\w+)\)", plan)
assert encoded == ["names", "b", "revision"], encoded

# An optional original performance the storyboard cannot use is dropped before
# validation and reported, on every path that asks for a storyboard. A reason
# that reaches the model or the user names its one cause.
request = between(service, "func reviewedBoard(", "\n    }\n")
assert request.count("amend:amend") == 2, "both the plan and the revision are amended"
assert "amended.omitUnusablePerformances(brief: brief, cuts: clock(board))" in request
asked = between(service, "func ask<T:Decodable>(", "\n    }\n")
ordered(asked, "board.spacingForGeneration()", "board = placement.board", "let amended = await amend(board)", "if let adjusted = board as? T { value = adjusted }",
        "try await validate(value)", "本机省略原创表演")
omit = between(service, "mutating func omitUnusablePerformances(", "\n    }\n")
for required in ("FilmActionMatch.reservedShots(brief).union(recalled)", "FilmSceneContinuity.recalledShots(brief)",
                 "lockedShots.contains(i)", "Self.hasPerformanceContact(shots[i])",
                 "let holders = try? propHolders()", "holders?[i].values.contains(performance.actor) == false",
                 "performance.valid", "actors.insert(performance.actor).inserted", "shots[i].gestureTiming == nil",
                 "Self.performanceFits(shots[i]", "performance.validateTiming(clock[i])",
                 "shots[i].originalPerformance = kept.isEmpty ? nil : kept", "shots[i].avoidActorOverlap = nil"):
    assert required in omit, required
assert "shot.moves.contains(where: contactMoves.contains)" in service
assert "需无接触无道具" not in service, "the combined rule is gone"
for source in (movie, director):
    ordered(source, "let clock: @MainActor (DirectorBoard) -> [Range<Int>]", "client.reviewedBoard(system:instruction")
    assert "cuts:clock" in source
# A film asked for in the user's own words still reaches the film route, while
# 重新做 and anything that addresses an existing layer stay editor commands.
assert "let plain = s.range(of:" in service and "let request = plain ||" in service
assert "(?!了|过|的|好)" in service and "重新(?!做)" in service
assert "return (request || !talkedAbout && wants || fromAttachment) && video" in service

# Independent index oracle for the editing/production receipts. Repeated
# sentences have distinct numerical owners even when their text is identical.
for count in range(1, 25):
    authored = list(range(1, count + 1))
    rows = ([None] if count == 1 else []) + authored + ([None] if count < 3 else [])
    assert len(rows) == max(3, count)
    for shot, line in enumerate(rows):
        if line is not None:
            assert shot == line - 1 + int(count == 1)
print("PASS source-only: local novel draft, clock, actor repair and 24 index plans")


# The production paths persist once at the editable document boundary.
run = between(movie, "func runFilmSeries(", "func filmDrawingOffer(")
ordered(run, "func save() throws", "func finishPending(activate:Bool)", "library.publish",
        "next.adoptPublication(published)", "try store(next)", "library.finishPublication",
        "func stage(", "library.stagePublication", "next.pendingPublication =", "try store(next)",
        "try finishPending(activate:false)", "for (i,episode)", "stageEpisode:", "await startConversationFilm(",
        "worker.verifiedPackage(delivered,at:package)", "run.deliveries[index].packageDigest = digest",
        "worker.publishMovie", "worker.volumes", "try stage(master", "try finishPending(activate:true)")
assert "try check()" in run and "run.deliveries[index].ready = true" in run
retake = between(movie, "func prepareFilmMotionReview(", "func repairInstalledFilmShot(")
ordered(retake, "DirectorService(", "provider.ask(ShotMotionRetake.self", "worker.motionReview",
        "func applyFilmMotionReview", "project == review.original", "mutate(label:")
stage = (app / "App/DirectorStage.swift").read_text()
assert "for frame in 0..<total where !cut.contains(frame)" in stage
exchange = (app / "IO/MohoExchange.swift").read_text()
assert "guard before != after else { return original }" in exchange
assert "sourceRecord.dropFirst(46) == outputRecord.dropFirst(46)" in exchange
print("PASS source-only: guarded motion retake, resumable episode queue, and native package resource preservation")

# Both buttons apply the same post-credit grammar to bare prose. Explicit
# local-only and locked requests must not enter the automatic episode path.
buttons = between(chat, "enum ChatStoryAction {", "\n}\n")
ordered(buttons, "static func offerSeries", "!DirectorRequest.requestsLocalOnly(raw)",
        "!FilmAgentStory.ShotTiming.claims(raw)", "FilmAgentStory.NovelEditPlan.byteLimit")
ordered(buttons, "private static func compose", "preview || input.preview", "return prefix + input.prompt",
        'let header = "小说成片："', "return prefix + local + lead + header")
assert 'novel ? "小说成片：" : "剧情成片："' not in buttons
ordered(chat, "private func submitStory", "ChatStoryAction.offerSeries", "showFilmSeries = true",
        "return", "sendFromComposer(request)")

# Independently check the two-actor solution for all legal ordinary placements.
# The reserved embrace gap is tested separately by the Swift board suite.
assert "private static let gap = 18" in service
assert "board.shots[i].end = end" in service
def space(x, y):
    if y-x >= 18:
        return x, y
    first = max(12, min(70, (x + y - 18 + 1) // 2))
    return first, first + 18
assert space(45,55) == (41,59)
for x in range(12,89):
    for y in range(x,89):
        a,b = space(x,y)
        assert 12 <= a < b <= 88 and b-a >= 18 and space(a,b) == (a,b)
        if y-x < 18:
            assert (a-x)**2 + (b-y)**2 == min((k-x)**2 + (k+18-y)**2 for k in range(12,71))

# A valid stationary body does not require a walk-cut marker. The validation
# and stage compiler reserve the same walk windows, without freezing the film.
assert "keepsWalk" not in omit
ordered(omit,"FilmWalkMatch.flagged(beat)", "walkShots.insert(i)", "walkShots.insert(i-1)",
        "walkShots.contains(i)", "performance.validateTiming(clock[i])", "return actors.insert")
walk = between(service,"func validateContinuousWalk(", "\n    }\n")
assert "run.shots.allSatisfy { shots[$0].originalPerformance == nil }" in walk
assert "reservedWalkShots.allSatisfy({ board.shots[$0].originalPerformance == nil })" in stage
ordered(service,"upper.travel == nil", "upper.body = nil", "upper.steps = nil", "upper.valid && supported(rest)")
ordered(movie,"let settled = staged.omittingUnsupportedPerformances", "motionWarnings[number-1",
        "var finalFindings = motionWarnings", "stageAudit[i].messages", "reviewShots:reviewNumbers", "report.needsReview")
assert "chat.agent.review" in chat

# Joining must use every MP4, independently of the editable package budget.
# Only fully installed episodes can be joined with no model configuration.
ordered(run, "completed.isSubset(of:requested)", "let needsCloud = completed != requested",
        "localJoin == run.plan.id, !needsCloud", "if delivered == nil", "guard effectivePlannerKind == .cloud",
        "worker.hasBoundMovie(clip,digest:expected)", "worker.publishMovie", "let reviewed = run.deliveries[index].sourceBoundMovieDigest",
        "movies.append(BatchMovie(url:video,spec:spec,digest:reviewed))",
        "run.deliveries[index].ready = true", "movies.count == run.plan.episodes.count",
        "run.combinedDigest = try await worker.join(movies", "run.combined = true", "run.finished = true")
join = between(movie,"func join(_ movies:", "\n    }\n")
ordered(join, "try verifyInputs()", "movies.count == 1", "BatchReelPlan(movies)",
        "NativeBatchReel.assemble(plan,to:temp", "try verifyInputs()", "try BatchCheckpoint.digest(temp)",
        "try Task.checkCancellation()", "rename(temp.path,destination.path)", "return digest")
assert "chat.series.shareMovie" in chat and "chat.series.combine" in chat
print("PASS source-only: shared novel parsing, spacing, body and walk scope, review notes and verified series delivery")

# Independent checks for stationary pelvis compensation at unequal shutter
# intervals. The closed-form cone envelope must match the two linear sweeps.
from math import hypot, sqrt
from random import Random
rand = Random(726)
ordered(stage,"static func plantedDrop(", "static func plantedEnvelope(",
        "static func applyOriginalSupport(", "low=max(low,range.lowerBound)",
        "high=min(high,range.upperBound)", "plantedEnvelope(limits,times:times)",
        "IK.solve(root:leg.hip", "target.y-drops[index]", "director:pelvis-fit:")
assert "x:$0.x,lift:adjust($0.lift)" in service
assert "allowPelvisFit != true || (body != nil && steps == nil && travel == nil)" in service
for case in range(1000):
    times=[0.0]
    for _ in range(24):
        times.append(times[-1]+rand.uniform(0.001,0.05))
    low=[rand.uniform(0,8) if 7<=i<=17 else 0.0 for i in range(len(times))]
    path=low[:]
    for i in reversed(range(1,len(times))):
        path[i-1]=max(path[i-1],path[i]-36*(times[i]-times[i-1]))
    for i in range(1,len(times)):
        path[i]=max(path[i],path[i-1]-36*(times[i]-times[i-1]))
    for t,y in zip(times,path):
        assert abs(y-max(v-36*abs(t-s) for v,s in zip(low,times)))<1e-8
    a,b=rand.uniform(50,120),rand.uniform(50,120)
    dx=rand.uniform(-a-b,a+b)
    dy=rand.uniform(1,a+b+10)
    lower=max(0,dy-sqrt(max(0,(a+b)**2-dx**2)))
    upper=min(8,dy-sqrt(max(0,(a-b)**2-dx**2)))
    for j in range(33):
        shift=j/4
        possible=dy>=shift and abs(a-b)<=hypot(dx,dy-shift)<=a+b
        assert possible==(lower<=shift<=upper)

# A relay uses actual hands. Its review must see release, midpoint and catch.
ordered(service,"func propHolders()", "owners[key]=receiver", "history.append(owners)")
assert "let holders = try propHolders()" in service and "abs(giver-receiver)==1" in service
assert "holders[i].values.contains($0.actor)" in service
assert "shots.contains(where: Self.hasPerformanceContact)" not in service
assert "catcher>sender ? 1.0 : -1.0" in stage
assert "exchangeSide:rigs[i].reference == nil ? DirectorBoard.exchangeSide" in stage
for span in range(11,1440):
    pad=(span*22+50)//100
    assert pad==int(span*0.22+0.5) and 0<pad<(span+1)//2<span-pad<span
assert "lastVisit[scene]=i" in service and "plan.returnFrom=j+1" in service
assert "priorHolders:FilmSeriesContinuity.knownHolders(earlier)" in movie
assert "FilmSeriesContinuity.handoffWarnings(board,prior:assets.priorHolders)" in movie
ordered(movie,"var shotRepair=try DirectorShotRepair.plan","let retry=shotRepair.gentler",
        "script.shotRepair=retry","voiceScript.shotRepair=retry","let second = try await inspect",
        "guard second.allSatisfy","progress?.visualPassed = true")
assert "owners[i].isEmpty && !DirectorBoard.hasPerformanceContact(shot)" in service
assert "moderated != true,!gestures.isEmpty" in service
assert "chat.story.reviewedMovie" in chat
ordered(chat,"private func submitReviewedStory", "attachments.isEmpty", "ticket.configuration==vm.filmConfigurationID",
        "ChatStoryAction.reviewedMovie(ticket.draft)", "sendFromComposer(request,reviewConfiguration:ticket.configuration)")
assert "vm.filmConfigurationID==reviewConfiguration" in chat
print("PASS source + reference math: 1000 irregular hip paths, 33000 leg reach probes, 1429 relay clocks, scene references and bounded visual retake")

# An unrelated shot must not be stripped or refused because another cut
# carries a continuity directive. Check both plan passes and the native stage.
assert "FilmActionMatch.hasRequest(brief)" not in omit and "FilmSceneContinuity.requested(brief)" not in omit
pairs=(app / "App/FilmActionMatch.swift").read_text()
recalls=(app / "App/FilmSceneContinuity.swift").read_text()
ordered(pairs, "func reservedShots(", "where requested(beat)", "result.insert(i)", "result.insert(i-1)")
ordered(recalls, "func recalledShots(", "FilmAgentStory.shotBeatAlignment", "recall(beats[$0]")
ordered(service, "let matchedShots = FilmActionMatch.reservedShots", "if matchedShots.contains(i)", "if recalledShots.contains(i)")
ordered(stage, "let matchedShots = Set(matches.flatMap", "matchedShots.union(recalledShots).allSatisfy",
        "targets.isDisjoint(with:matchedShots)", "shotRepair.camera.isDisjoint(with:FilmSceneContinuity.cameraLocks")
assert "motion.curves = motion.curves.filter" in service and "supported(probe)" in service
for n in range(3,25):
    for cut in range(1,n):
        matched={cut-1,cut}
        for recall in range(2,n):
            locked=matched|{recall}
            kept=[i for i in range(n) if i not in locked]
            assert all(i+1!=cut and i!=cut and i!=recall for i in kept)
            assert len(kept)==n-2-int(recall not in matched)

# A pending job can never be counted as checked, including on relaunch.
ordered(run, "localRecheck == run.plan.id, !needsCloud", "stageEpisode:", "seed:seed", "worker.hasBoundMovie(clip,digest:expected)",
        "delivered.matchesReview(priorDigest)", "invalidateReview()", "try save()", "worker.publishMovie",
        "worker.requireMovie(clip.url,digest:digest)", "worker.recheck(clip", "worker.requireMovie(clip.url,digest:digest)",
        ".record(digest:digest,shots:result.shots", "let reviewed = run.deliveries[index].sourceBoundMovieDigest",
        "movies.append(BatchMovie(url:video,spec:spec,digest:reviewed))", ".ready = true", "try save()")
ordered(movie, "func publishMovie(_ video:", "NativeBatchReel.verify(.init(url:temp", "requireMovie(temp,digest:digest)",
        "rename(temp.path,clip.url.path)")
ordered(movie, "func recheck(_ clip:", "FilmAgentMedia.verify(clip.url", "flagged.formUnion(pictures",
        "FilmAgentMedia.verifySound(clip.url", "flagged.formUnion(receipt.findings")
assert "run.deliveries.filter { $0.requiresAttention }" in run
assert "delivery.reviewPending" in chat and "localRecheck:progress.plan.id" in chat
assert "storyButtons(inMenu:true)" in chat and "storyButtons(inMenu:false)" in chat
assert "含重试最多 8 次请求" not in chat
# The hinge model must agree with blending two rotated unit vectors.
# Check the authored stops, including both directions and exact rest.
from math import sin, cos, radians, sqrt
ordered(stage, "static func hingeGain(", "1-4*weight*(1-weight)*sine*sine",
        "min(0.14", "static func bindHingeCorrection(", "MeshBuilder.triangle(",
        "terminal<1e-6", "2.5/sample.radial.length", "SmartShapeTrack(driver:ids[1]",
        "draft.validateSmartShapes", "layer=draft", "layer.weightOverrides = Dictionary",
        "bindHingeCorrection(limb,to:&layer,sourceBounds:driver.art.bounds,sleeve:sleeve)")
for w in range(101):
    weight = w/100
    for angle in range(-120,121):
        a = radians(angle)
        blended = abs((1-weight)+weight*complex(cos(a),sin(a)))
        scale = sqrt(max(.25,1-4*weight*(1-weight)*sin(a/2)**2))
        assert abs(scale-blended)<1e-12
        gain = min(.14,max(0,1/scale-1))
        assert blended <= blended*(1+gain) <= 1+1e-12
        if angle == 0 or w in (0,100):
            assert gain < 1e-12

# One clock and a single cast binding for both review rounds and delivery.
ordered(movie, "func stageFaces(", "FilmAgentStory.performDrawing(", "shots:board.shots",
        "repair:script.shotRepair", "func inspect(", "stageFaces([:],in:&posed)",
        "worker.reviewFrames(reviewCopy", "try await inspect(film)", "try await inspect(film,repair:",
        "DirectorStage.turnChecks(", "motionWarnings[result.shot", "try stageFaces(prepared,in:&film)")
ordered(service, "func listenerGain(", "actor == cue.actor, cue.timing == nil, gain.isAmplitude",
        "blocking[i].start == blocking[i].end")
ordered(stage, "guard !times.isEmpty,(p.layers.count+p.bones.count)", "if let floor = stationaryFloor",
        "toe.distance(to:anchor)", "p = draft", "let stationary = !walking", "var planted = p",
        "stationaryFloor:stationary", "if bridge != nil { p = planted; break }", "static func turnChecks(")
ordered(story, "static func listening(", "if role == actor { return nil }", "right != mirrored",
        "window.start+2,window.peak-1", "pose(window.release,delta)", "pose(last,.zero)",
        "try track.validate(for:art)", "listeners.append(listener)", "response.start,response.peak")
# Exhaust every legal short response window. Peaks and releases must never
# duplicate a pupil key, including at a 0% start and 100% finish.
for last in range(23,40):
    for start in range(last-7):
        for peak in range(start+3,last-4):
            for release in range(peak+2,last-2):
                for end in range(release+3,last+1):
                    arrival = min(start+2,peak-1)
                    keys = [0]+([start] if start else [])+[arrival,release]+([end] if end<last else [])+[last]
                    assert sorted(set(keys)) == keys and start < arrival < peak
                    assert .73*1.1 < 1
print("PASS source + math: 24341 hinge samples, reaction clocks, review and turn fallback wiring")
# One clock drives role changes, native layer and bone keys, and the
# three stills used by both the first review and the retake.
ordered(service, "struct Duel:", "func sample(_ frame:Int)", "func duelBeats(",
        "duel.counter && i == count-1 ? 1-lead : lead", "if s.duel != nil", "holders[i].isEmpty",
        "shot.duelBeats(cut).isEmpty", "positions == staging[i].end",
        "shot.duel == nil && shot.handshakeBeat", "return [lead.loaded,lead.peak",
        "shots[i].duel != nil", "plan.frames = try actingFrames(", "peaks+[voice]",
        "guard gain == .softer,shot.moves[actor]")
ordered(stage, "func poseDuel(", "let phase = beat.sample(frame)", "offset.rotated(",
        "let shoulder = guardPose", "let elbow = flex", "if rig.drawnTrails[part] == nil",
        "anim.rotation.setKey(time:time,value:turn", "func duelClearance(",
        "ink.canvas.bounds", "func stageDuel(", "turnExposureSamples(beat.loaded",
        "for gain in [1.0,0.8,0.65]", "var draft = p", "try poseDuel(",
        "try duelClearance(", "if gap >= 4", "repair?.gestures[shot]?[actor]",
        "let reduced = result.gain", "try duelClearance(", "p = result.project",
        "static func duelNotes", "let baseAction = shot.duel", "try stageDuel(rigs")
ordered(movie, "DirectorBoard.duelInstruction", "board.requireDuelArt(reused)",
        "board.requireDuelArt(parts)", "DirectorStage.duelNotes(",
        "DirectorVisualReview.actingFrames(", "FilmShotPictureAudit.checkpoints(")
duels = 0
for counter, minimum in [(False,18),(True,36)]:
    for count in range(minimum,241):
        for role in (0,1):
            left, right = 37, 37+count-1
            split = (left+right)//2
            spans = [(left,split,role),(split,right,1-role)] if counter else [(left,right,role)]
            review = []
            for a,b,striker in spans:
                peak = a+int((b-a)*.46+.5)
                wind = peak-min(5,max(3,(b-a)//5))
                release = peak+min(2,max(1,(b-a)//18))
                assert a < wind-2 < wind < peak-1 < peak < release < b
                if not review:
                    review.append(wind)
                review.append(peak)
                if not counter:
                    review.append((release+b)//2)
                def smooth(t, start, end):
                    v = max(0,min(1,(t-start)/(end-start)))
                    return v**2*(3-2*v)
                for f in range(a,b+1):
                    settle = 1-smooth(f,release,b)
                    attack = smooth(f,wind,peak)*settle
                    evade = smooth(f,wind-2,peak-1)*settle
                    assert 0 <= attack <= evade <= 1
                    if f == a or f == b: assert attack == evade == 0
                    if peak <= f <= release: assert attack == evade == 1
                assert striker in (0,1)
            assert len(set(review)) == 3 and review == sorted(review)
            duels += 1

# A local pop requires a connected L or square, never two strips separated
# by the right edge of a row. Cover all positions, all admissible lengths.
ordered(movie,"func localPops(", "first+2", "motion[f-2]", "f+length+1 < end",
        "distance(prior,left,tile)", "distance(right,next,tile)", "changed.count",
        "tile%columns < columns-1", "square.filter(changed.contains)",
        "func checkpoints(", "issue.first-1,issue.last+1", "localPops(motion,first:first,end:end")
ordered(chat, "deliveryReport?.pictureFrames(", "ForEach(checks", "vm.scrub(to:")
def patch(tiles):
    return any(len(tiles & {i,i+1,i+16,i+17}) >= 3 for i in range(128) if i%16 != 15)
assert not patch({15,16,31,32}) and not patch({1,34,84,127})
patches = 0
for i in range(128):
    if i%16 == 15: continue
    block = {i,i+1,i+16,i+17}
    for missing in block:
        assert patch(block-{missing})
        patches += 1
for n in range(1,121):
    for width in (1,2):
        candidates = [f for f in range(2,n) if f+width+1<n]
        assert len(candidates) == max(0,n-width-3)
        assert all(0<=f-2 and f+width+1<n for f in candidates)
print("PASS source + reference math:",duels,"duel clocks and roles,",patches,"local patch positions")
print("PASS source + index reference: local continuity protections, binding fallback, episode review and recovery")

# Actor artwork can be revised, cached, mirrored and installed by different
# paths. All routes need the same palette and geometry protections.
art = (app / "App/DirectorArt.swift").read_text()
ordered(art,"enum DirectorCelPaint", "hint.count == 4", "shape.gradient == nil",
        "edge-0.008", "edge+0.008", "return part.withArt(art)")
ordered(art,"cel:paths.count == piece.paths.count ? piece.cel : nil",
        "piece.paths.filter(Self.usableContour)", "part.art.shapes.count == p.paths.count",
        "DirectorCelPaint.apply(p.cel,to:part)", "part.withLimb(chain)")
ordered(art,"func distinctPortrait(", "normalized(_ art:", "Set(profile).subtracting(reference)",
        "changed(next,other),changed(other,next)", "redrawn(next,profile", "redrawn(other,reference")
ordered(art,"func matchedPaint(", "matches.count == 1", "DirectorCelPaint.match(",
        "static func fittingSpeech(", "mouths.count == 4", "AffineTransform.translation(head.pivot)",
        "AffineTransform.translation(-face.pivot)", "face.art.transformed(by:transform)",
        "VectorArt(shapes:paths).transformed(by:transform)", "head.withArt(replacement).withHair(",
        "face.hair?.map { $0.transformed(transform) }", 'original.map { $0.joint == "头" ? fitted : $0 }')
ordered(service,"func drawActorAngle(", "master.modelSheet", "master.matchedPaint(",
        "anchor.validateAngle(", "checkOtherView(", "master.validateAngle(",
        "func redrawOriginalActor(", "master.modelSheet", "try anchor.validate(parts)",
        "try master.validate(parts)", "DirectorIdentityAnchor.fittingSpeech(", "drawing.fittedGuide(")
ordered(movie,"var modelParts:[DirectorPart]?", "modelParts:modelParts?.map",
        "addingSpeech:true", "modelParts = modelParts ?? reused", "lockedColors.isEmpty ? (try? master.matchedPaint($0)) : $0",
        "DirectorWardrobe.requirePalette(lockedColors,in:matched)", "master.validateAngle(", "checkOtherView(", "modelParts = previous.parts",
        "DirectorDrawing.detailNotes(")
ordered(stage,"try anchor.validateAngle(drawing", "DirectorIdentityAnchor.checkOtherView(",
        "install(.drawing(drawing)")
from math import isclose, radians, cos, sin, hypot
for degree in range(360):
    dx,dy = (f(radians(degree))/2 for f in (cos,sin))
    a,b = (0.5-dx,0.5-dy),(0.5+dx,0.5+dy)
    assert all(0 <= v <= 1 for v in a+b)
    assert isclose(hypot(a[0]-b[0],a[1]-b[1]),1)
    assert isclose(1-a[0],b[0],abs_tol=1e-12)
for edge in range(40,86):
    assert 0 < edge/100-.008 < edge/100+.008 < 1
for channel in range(256):
    shades = [(channel*(100-d)+50)//100 for d in range(8,33)]
    assert 0 <= min(shades) <= max(shades) <= channel
    assert shades == sorted(shades,reverse=True)
    if channel >= 38: assert shades[0] < channel
# All lips and eyes must move in register with the neck, even off centre.
for percent in range(75,134):
    scale = percent/100
    for neck in (-60,0,43):
        for pivot in (-80,7,55):
            def fitted(x): return neck+scale*(x-pivot)
            assert fitted(pivot) == neck
            for eye,lip in [(-421,-355),(-397,-365),(-450,-361),(-415,-332)]:
                assert isclose(fitted(lip)-fitted(eye),scale*(lip-eye))
print("PASS source + reference math: actor art, 360 light directions, 6400 shades, 2124 neck registrations")

# A drawing is identified by actor AND angle. Repeated observations are
# coalesced. Legacy whole-asset findings dominate only their own drawing.
ordered(service,"enum Detail:String", "struct ArtScope:", "details.formUnion",
        "func recheck(", "angle(shot.shot-1,note.actor) == angle(index,note.actor)",
        "Set(notes.map(", "actors.contains(note.actor)", "names.contains($0.joint)",
        "DirectorVisualReview.recheck(previous", "views[view,default:.init()].include(note)",
        "actors[actor,default:.init()].include(note)", "actors.count+views.count <= 3",
        "redrawActor(actor,nil,scope)", "redrawActor(view.actor,view.angle,scope)")
ordered(art, "struct Retouch", "targets.isSubset", "part.skinChain", "part.embrace",
        "private func supports(", "point.distanceToSegment(", "sites.allSatisfy",
        "pieces.count == targets.count", "piece.limb == nil", "piece.paths.allSatisfy",
        "part.skinChain?.valid", "supports(part,with:art)", "part.withArt(art)",
        "targets.contains(part.joint) ? keepShading(matched[index],from:part) : part")
ordered(service, "func drawActorAngle(", "original:rejected,targets:scope.joints",
        "patch.apply(drawing.pieces", "anchor.validateAngle(", "func redrawOriginalActor(",
        "original:parts,targets:scope.joints", "if speaking && !keepFace",
        "drawing.checkedFace(parts:repaired,offset:0)", "preserveGuide(retainedGuide",
        "patch.apply(drawing.pieces", "try validateParts(takeInk", "speaking ? retainedMouths")
for source in (movie,director):
    ordered(source,"editable:DirectorVisualReview.editable(", "redrawActor:{ i,angle,scope",
            "scope:scope", "inspect(film,repair:shotRepair,previous:findings)",
            "guard second.allSatisfy")
from itertools import product
jobs = list(product(range(2),("profile","front","back")))
events = list(product(jobs,("eye","sleeve",None)))
cases = 0
for sequence in product(events,repeat=3):
    whole, local = set(), {}
    for key,detail in sequence:
        if detail is None: whole.add(key)
        else: local.setdefault(key,set()).add(detail)
    assert whole | local.keys() == {key for key,_ in sequence}
    for job in jobs:
        observed = {detail for key,detail in sequence if key == job}
        assert (job in whole) == (None in observed)
        assert local.get(job,set()) == observed-{None}
    cases += 1
# L-shaped sleeve and solid sleeve have the same box, different elbow coverage.
def covered(point,polygon):
    x,y = point
    crossings = 0
    for (x0,y0),(x1,y1) in zip(polygon,polygon[1:]+polygon[:1]):
        if (y0>y)!=(y1>y) and x < x0+(y-y0)*(x1-x0)/(y1-y0): crossings += 1
    return crossings%2 == 1
for flip in (-1,1):
    for shift in range(-80,81):
        def pos(x,y): return (flip*x+shift,y)
        full = [pos(70,-415),pos(100,-415),pos(100,-315),pos(70,-315)]
        bent = full[:2]+[pos(100,-390),pos(73,-390),pos(73,-315),full[-1]]
        assert covered(pos(75,-405),bent) and covered(pos(85,-357),full)
        assert not covered(pos(85,-357),bent)
print("PASS source + reference: localized art review,",cases,"repair sequences and 322 rig coverage probes")

# Hair relies on explicit grouped contours. Geometry cleanup, retouch and
# resizing must preserve a verified mapping or drop the hint altogether.
ordered(art,"struct HairLock:", "first <= art.shapes.count-count", "func withHair(",
        "used.isDisjoint(with:slots)", "lock.slots(in:art)", "hair?.map { $0.transformed(.scale(-1,1)) }",
        "func locks(offset:", "let face = guide(", "locks.filter", "return (protected,poses,face)",
        "painted.withFingers(piece.digits())", "repaired.withHair(piece.locks())", "hair:paths.count == piece.paths.count ? piece.hair : nil",
        "piece.paths.filter(Self.usableContour)", "withHair(p.locks(offset:offset))")
ordered(stage,"func bendHair(", "distance > 0", "let theta = along/radius", "func bakeHair(",
        "head.pointAnimation == nil", "240_000/points.count", "for cut in cuts where !cut.isEmpty",
        "var swing =", "let velocity =", "let acceleration =", "for i in indices[k]",
        "hold:end == 0", "track.validate(for:art)", "head.pointAnimation = track",
        "try applyHair(parts,rig:rig,cuts:visible", "try installActorAngles(",
        "try applyHair(drawing,rig:rig,cuts:holds")
ordered(story,"func performDrawing(", "tags.contains(DirectorStage.hairTag)", "let remaining = VectorArt(",
        "try hair.validate(for:ink)", "elementsEqual(base.dropFirst(keep))", "key.positions.prefix(keep)",
        "try trimmed.validate(for:remaining)", "p.layers[h].pointAnimation = trimmed", "p.layers[h].art = remaining")
assert "return (face.parts,face.poses,face.guide)" in service

# Independent circular-arc construction in the local tangent/normal frame.
# Reflection reverses curvature and normal but not root attachment or length.
from cmath import exp as rotate
def curve(length,angle,s,w):
    pinned = length*.15
    if s <= pinned or not angle: return complex(s,w)
    r = (length-pinned)/angle
    d = min(s,length)-pinned
    return pinned+1j*r+complex(max(0,s-length),w-r)*rotate(1j*d/r)
trials = 0
for length in (22,41,96,140,250):
    for n in range(-34,35):
        angle = n/100
        for i in range(-4,29):
            s = length*i/20
            a = curve(length,angle,s,0)
            b = curve(length,angle,s,.2*length)
            assert abs(abs(b-a)-.2*length) < 1e-9
            assert abs(b.conjugate()-curve(length,-angle,s,-.2*length)) < 1e-9
            if i <= 3: assert abs(a-s) < 1e-9
            if 3 < i < 20:
                delta = 0.0001*length
                assert abs(abs(curve(length,angle,s+delta,0)-a)/delta-1) < 1e-7
            trials += 1
# Spring response, a direction reversal, and a stationary hold. The
# actual frame interval is integrated even on skipped storage frames.
for rate in (24,30,60,120):
    for flex in range(1,101):
        omega = 26-13*flex/100
        substeps = (120+rate-1)//rate
        dt = 1/(rate*substeps)
        swing = velocity = 0.
        for frame in range(rate*3):
            goal = (.32 if frame<rate//2 else -.32 if frame<rate else 0)
            for _ in range(substeps):
                velocity += dt*(omega**2*(goal-swing)-1.25*omega*velocity)
                swing += velocity*dt
            assert abs(swing) < .4
            if frame == rate//2-1: assert swing > .29
            if frame == rate-1: assert swing < -.28
        assert abs(swing) < 1e-6
print("PASS source + reference: hair contour groups,",trials,"arc probes and 400 spring responses")

# A palm has a rigid terminal slot while each finger remains point-editable.
ordered(art,"struct Finger:", "first <= art.shapes.count-count", "func withFingers(",
        "digits.count == 5", "used.isDisjoint(with:slots)", "covered(palm)", "finger(digit.tip)",
        "withFingers(fingers?.map", "func digits(offset:", "fingerInstruction", "painted.withFingers(",
        "part.fingers != nil && repaired.fingers == nil", "fingers:paths.count == piece.paths.count",
        "piece.paths.filter(Self.usableContour)", "withFingers(p.digits(offset:offset))")
ordered(stage,"func flightFrames(", "func handPose(", "handoff == .withdraw", "floor(span/2)",
        "let flight = flightFrames(cut)", "if holding", "shot.duelBeats(cut)", "func fingerPoint(",
        "guard along > 0", "let delay =", "let projection =", "let pad =", "func waveSpan(",
        "matches[index]", "match.gesture == .wave", "match.start..<(match.last+1)",
        "run.times.first", "run.times.last", "func waveBeat(", "cue.phase(frame,in:window)", "func bakeFingers(",
        "layer.boundBoneIDs.count == 3", "layer.pointAnimation == nil", "pointRig = Array(repeating:2",
        "let span=waveSpan(", "matches:matches,walks:walks", "waveBeat(", "sharedCarryPhase(",
        "hold:end", "track.validate(for:ink)", "layer.tags.append(fingerTag)",
        "let owners = try board.propHolders()", "try applyFingers(parts,", "matches:matched",
        "let (release,catchFrame) = flightFrames(cut)", "try applyFingers(drawing,", "layer.tags.contains(fingerTag)")
ordered(stage,"func bakeEyes(", "let span=waveSpan(", "matches:matches,walks:walks",
        "waveBeat(", "wave.watch", "try applyEyes(parts,", "matches:matched,walks:walks")
ordered(service,"DirectorStage.flightFrames(cuts[i])", "Check readable grips", "func drawActorAngle(",
        "DirectorPart.preserveFingers(", "func redrawOriginalActor(", "DirectorPart.preserveFingers(")
assert "tags.contains(DirectorStage.fingerTag)" in movie
# Reference on every 24 fps shot length from two seconds to one minute.
# Include both integer keys that are interpolated at a fractional transfer.
def hand_ramp(x):
    t = min(1,max(0,x))
    return t*t*(3-2*t)
for count in range(48,1441):
    start, span = 17,count-1
    lo, hi = span//2, (span+1)//2
    first, last = lo/span,hi/span
    for key in {0,lo,hi,span}:
        u = key/span
        give = 1-hand_ramp((u-last)/(.58-last))
        take = 1-hand_ramp((first-u)/(first-.45))
        assert (give,take) == ((1,0) if key==0 else (0,1) if key==span else (1,1))
    # Cross-check the independent integer timing used in the throw audit.
    windup = (22*span+50)//100
    assert int(.22*span+.5) == windup
    release,catch = start+windup,start+span-windup
    assert start+3 <= release < catch <= start+span-3
    for frame in (release,release+1,catch-1,catch):
        assert hand_ramp((release-frame)/3) == hand_ramp((frame-catch)/3) == 0
# The maximum pad squash must not invert the projected last phalanx.
for step in range(101):
    for delay,scale in zip((.18,.11,.06,.03,0),(.96,.88,.96,1,1.05)):
        curl = scale*max(0,(step/100-delay)/(1-delay))
        assert max(.20,cos(1.45*curl)) > .045/.36
print("PASS source + reference: finger rigs, 1393 handoff and flight clocks, 505 compression probes")

# One or two eyes on a silent head. A full speaking redraw instead
# reserves its own faceInk suffix before the hair track is split.
ordered(art, "struct EyeGroup:", "first <= art.shapes.count-eye-brow", "func withEyes(",
        "occupied.isDisjoint(with:range)", "Speaking.PupilTravel(", "if boxes.count == 2",
        "func preserveEyes(", "copy.withEyes(eyeGroups)", "func eyes()", "static let eyeInstruction",
        "protected[i].withProfileEye(profile)", "preserveEyes([part],in:[eyes])",
        "eyeGroups:paths.count == piece.paths.count", "piece.paths.filter(Self.usableContour)",
        "withEyes(p.eyes())", "let reference = oldHead.eyeLine", "candidate.height/reference.height")
ordered(stage, "func duelEyes(", "let phase = beat.sample(frame)", "func eyePose(",
        "FilmAgentStory.listening(", "func bakeEyes(", "part.withEyes(groups)",
        "head.tags.contains(hairTag)", "PupilTravel(", "min(share.x,radius/eye.width)",
        "min(radius,share.x*eye.width)", "dy*pose.gazeY*scale", "let blend=closure*closure*closure", "point.x+dx*pose.gaze",
        "hair.keys.allSatisfy", "hair?.positions(at:time)", "key.positions[edit.slot]",
        "try track.validate(for:art)", "head.tags += [eyeTag", "try applyHair(parts",
        "try applyEyes(parts", "try applyHair(drawing", "if view.angle == .front",
        "try applyEyes(drawing")
ordered(story, "if let watch = duelGaze[k]", "listeners.append(listener)", "!beats.isEmpty,cues[k].isEmpty",
        "DirectorStage.duelEyes(", "duelGaze:duelGaze")
ordered(service, "let line = original.first", "view.angle == .back ? result.map", "preserveEyes(rejected",
        "try anchor.validateAngle", "preserveEyes(priorDrawing")
assert "tags.contains(DirectorStage.eyeTag)" in movie
ordered(stage, "func punchPoint(", "guard along > 0", "let shorten =", "let shift = -length",
        "func bakePunch(", "source?.positions(at:time)", "beat.sample(frame).reach*gain",
        "try track.validate(for:art)", "func poseDuel(", "try bakePunch(", "func duelClearance(",
        "ink.canvas.bounds", "try poseDuel(", "try duelClearance(")
# Verify the longitudinal map independently via cubic Bezier interpolation.
# Control points have positive gaps even at max gain. The derivative at
# each end agrees with the unwarped elbow and isotropically scaled fist.
punch_probes = 0
for i in range(101):
    gain = i/100
    end = 1-.105*gain
    zoom = 1+.16*gain
    ctrl = [0,1/3,end-zoom/3,end]
    assert all(b>a for a,b in zip(ctrl,ctrl[1:]))
    assert isclose(3*(ctrl[3]-ctrl[2]),zoom)
    previous = -1
    for j in range(201):
        t = j/200
        values = ctrl
        for _ in range(3):
            values = [a*(1-t)+b*t for a,b in zip(values,values[1:])]
        v = t-gain*(.105*t*t*(3-2*t)+.16*t*t*(1-t))
        assert abs(v-values[0])<1e-12 and v>previous
        previous = v
        punch_probes += 1
# Eyelid expansion and brow shear share a gap, including intermediate
# frames between the maximum surprise and attack poses.
eye_probes = 0
for gap in (.125,1,5,24,90):
    for height in (3,8,15,26,70):
        for clearance in (0,.1,2,8,60):
            for j in range(101):
                t = j/100
                aperture = min(.08+1.17*t,1+.6*gap/height)
                top = (1-aperture)*height/2
                shift = max(-clearance*.6,min(gap*.24,(.15-.55*t)*height))
                shear = min(.35*clearance,.16*gap)
                assert shift-shear >= -clearance-1e-10
                assert top+gap-shift-shear >= .3*gap-1e-10
                eye_probes += 1
print("PASS source + reference: silent and speaking eyes,",eye_probes,"brow clearances,",punch_probes,"punch depth samples")

ordered(stage, "func torsoContact(", "paintCoverage(arm", "hand(q)", "func strikeContact(",
        "func stageHit(", "probe:true", "times.allSatisfy", "func stageDuel(", "if beat.impact",
        "try stageHit(", "func duelFabric(", "func duelEchoes(", "travel >= 24", "ghost.holdOpacityShutter",
        "func duelCamera(", "ensembleFits(", "p.camera = draft.camera")
ordered(service,"var strikes:Int?", "func recoil(", "let dodge = impact ? 0", "func torsoStrike(",
        "Self.torsoStrike(", "if lead.impact", "if beats.count == 3", "moments.count > 3")
for size in range(54,241):
    limits = [0]+[17*(i+1)+(size-52)*n//100 for i,n in enumerate([32,59,100])]
    assert limits[-1] == size-1
    assert all(b-a>=17 for a,b in zip(limits,limits[1:]))
for size in range(24,241):
    peak = int(.46*(size-1)+.5)
    assert peak < peak+2 < peak+5 < size-1
print("PASS combo spacing and torso recoil, 404 retimed shot lengths")
