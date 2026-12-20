"""Static native wiring + independent crash-window disk model; not Swift/LLM execution."""
from hashlib import sha256
from json import dumps, loads
from pathlib import Path
from tempfile import TemporaryDirectory

root=Path(__file__).resolve().parents[1]
app=(root/"Animuse/App/AppModel+FilmAgent.swift").read_text()

def ordered(text,*parts):
    pos=0
    for part in parts:
        assert part in text[pos:],f"missing or out of order: {part}"
        pos=text.index(part,pos)+len(part)

def between(text,a,b):
    return text.split(a,1)[1].split(b,1)[0]

series=between(app,"func runFilmSeries(","func filmDrawingOffer(")
ordered(series,"FilmSavedComposition.activeDrafts.insert(manifest)",".typeRegular,let saved=filmSeriesProgress",
    "existing?.pendingPublication == nil","func store(_ next:FilmSeriesProgress)",
    "try FilmSavedComposition.write(next,to:manifest)","run = next",
    "func finishPending(activate:Bool)", "run.checkedPendingPublication()",
    "FilmEpisodeCastStore.validatePending(cast", "library.publish(pending.reservation)", "next.adoptPublication(published)", "try store(next)",
    "library.finishPublication(pending.reservation)", "activatePublishedDocument",
    "func stage(", "library.stagePublication(project)", "FilmEpisodeCastStore.stage(bytes", "next.pendingPublication =",
    "try next.checkedPendingPublication()", "try store(next)", "try finishPending(activate:false)",
    "let completed = Set(run.deliveries.map", "for (i,episode)", "if delivered == nil",
    "run.predecessorCast(before:i,in:folder,library:library)", "if let cue=episode.wardrobe",
    "let inheritedCast,let predecessor", "visual.range(of:cue.actor,options:.literal)",
    "FilmSavedComposition.Cast.applyingWardrobe(cue", "guard effectivePlannerKind == .cloud",
    "run.plan.episodes.allSatisfy", "let draft = run.episodeDraft(i,in:folder)", "FilmEpisodeDraftScope(series:run.plan.id,episode:i",
    "$0.episodeDraftScope == scope", "FilmAgentAssets(draft:brief,stageEpisode:",
    "try stage(film,kind:.episode", "try finishPending(activate:true)", "await startConversationFilm",
    "worker.verifiedPackage(delivered,at:package)", "try stage(master,kind:.master", "try finishPending(activate:true)")
adopt=between(app,"func checkedPendingPublication()","func folder(in manifest:")
ordered(adopt,"saved.plan == plan.id","saved.index == deliveries.count","seed.starts.first == 0",
    "seed.previewFrames.count <= 24*6", "saved.index == masters.count",
    "func adoptPublication", "published.handle.id == pending.reservation.id",
    "PortableMedia.fingerprint(published.bytes) == pending.reservation.identity",
    "source.shots.map(\\.frames) == cuts", "cast.documentIdentity == pending.reservation.identity",
    "documentIdentity:pending.reservation.identity,castReceipt:pending.castReceipt",
    "story:project.productionSource?.storyState", "masters.append", "pendingPublication = nil",
    "func predecessorCast(before nextEpisode:Int", "$0.episode == nextEpisode-1", "guard let receipt=delivery.castReceipt else",
    "receipt.documentIdentity == identity", "receipt.series == plan.id,receipt.episode == nextEpisode-1",
    "FilmEpisodeCastStore.restore(receipt", "proof.requireStory(story)", "FilmSavedComposition.Cast.requireWardrobe(proof,bytes:bytes)")
ordered(app,"var publicationOwnsMedia = false","if !publicationOwnsMedia","scratch",
    "if let stage = assets.stageEpisode","FilmSavedComposition.Cast.freezeEpisode(board:board,script:script",
    "let publish = try stage(film,seed,cast)",
    "publicationOwnsMedia = true","try publish()","committed = documentEpoch",
    "phase = \"导出视频\"")
ordered(app,"func verifiedPackage(", "ProjectStore.library.openSnapshot(id:delivery.document)",
    "expected=delivery.documentIdentity, PortableMedia.fingerprint(bytes) != expected")
# No provider callback is reachable before the manifest replay. Existing media
# integrity checks remain downstream of classification, not treated as model work.
assert "startConversationFilm" not in between(series,"func finishPending(","if delivered == nil")
assert "confirmFilmVoice" not in series
assert "activatePublishedDocument" in series
assert 'filmProgressURL("cast")' not in series and 'filmProgressURL("draft")' not in series
ordered(app,"let isEpisode = assets.stageEpisode != nil","let castURL = !isEpisode && assets.canSaveProgress",
    "let series = try isEpisode ? assets.episodeCast.map", "if !isEpisode,hold == nil,",
    "if let castURL, let progress")
assert 'input:(isEpisode ? "" : taskReference(history)) + episode' in app
assert 'canSaveProgress && !previewOnly && stageEpisode == nil' in app
freeze=between(app,"static func freezeEpisode(","struct Dub:")
ordered(freeze,"case .drawing(let parts)=script.sources[i]", "old.identity == identity",
    "DirectorDrawing.Speaking.requireFrontMouths(false,in:art)", "let art=script.actorAngles[view]",
    "try validate(art,angle:view.angle)", "mouths:mouths[i],guide:guides[i]", "prefix(24)",
    "options.append(.init(actor:index,voice:take.voice,pitch:take.pitch))", "PropertyListEncoder().encode(frozen)")
assert not any(x in freeze for x in ('.pcm','.cues','miMoAPIKey','consentGrant','deliveryDigest'))
wardrobe=between(app,"static func applyingWardrobe(","/// Aliases are not identities.")
ordered(wardrobe,"role.name.utf8.elementsEqual(cue.actor.utf8)","let identity=bank.actors[index].identity",
    "DirectorWardrobe.apply([cue.recolor],to:actor.parts,angles:actor.angles ?? [:])",
    "actor.modelParts.map { try DirectorWardrobe.apply", "DirectorWardrobe.requirePalette(colors,in:exact.parts)",
    "role:actor.role,parts:exact.parts,mouths:actor.mouths,guide:actor.guide",
    "identity:identity,angles:exact.angles", "voices:bank.voices", "actorIdentity:identity,predecessor:predecessor")
ordered(app,"func requireRole(in cast:","name.utf8.elementsEqual(cue.actor.utf8)","func requireStory(",
    "$0.id == actorIdentity", "if let proof=pending.wardrobeProof", "proof.requireStory(pending.castStory)",
    "FilmSavedComposition.Cast.requireWardrobe(proof,bytes:bytes)", "library.publish(pending.reservation)",
    "try assets.wardrobeProof?.requireRole(in:board.cast)", "wardrobe:wardrobeByActor")
service=(root/"Animuse/App/ProductionAgent.swift").read_text()
ordered(service,"func inspectVisual(","current authorized base material, overrides historical color words",
    "The app locally applied the stated current garment palette", "func repairVisualAssets(",
    "scope.joints.isDisjoint(with:colors.keys)","guard views.keys.allSatisfy", "var revisedSets", "try await ask(DirectorScenery.self")
assert 'input:(isEpisode ? "" : taskReference(history)) + episode' in app
sets=between(app,"let authoredLocations=isEpisode","phase = \"角色预览\"")
ordered(sets,"FilmEpisodeSetArchive.authored(in:originalBrief)","saved?.locationDraftVersion == 1",
    "var originalSets = reusableSceneDraft", "FilmEpisodeSetArchive.reuse(authored:authoredLocations,places:places",
    "progress?.visualPassed=false", "if let accepted=lockedSets[name]", "originalSets[name]=accepted", "continue",
    "if let existing = originalSets[name]", "if !isEpisode,let existing = series?.sets?[name]", "client.ask(DirectorScenery.self")
ordered(app,"FilmEpisodeSetArchive.recorded(in:bytes)","run.predecessorCast(before:pending.index", "FilmEpisodeSetArchive.requireSuccessor(currentSets",
    "library.publish(pending.reservation)", "let pixelReview=visualConsent.enabled && !reusedAssembledArt",
    "var visualSamples: Int? = pixelReview && cachedVisualApproved ? count : nil", "if pixelReview && !cachedVisualApproved",
    "lockedSets:Set(lockedSets.keys)", "FilmEpisodeSetArchive.requireCurrent(lockedSets,current:revised.sets)",
    "if pixelReview && hasSpeech", "FilmEpisodeSetArchive.freeze(episode:scope.episode", "locationBank:locationBank,props:propLedger)")
ordered(service,"guard setNames.isDisjoint(with:lockedSets)","var revisedSets", "try await ask(DirectorScenery.self")


# Independent operation model, writing real local files with separate physical
# byte payload and atomic manifest. It does not invoke the Swift journal.
def write(path,value):
    tmp=path.with_suffix(".tmp")
    tmp.write_bytes(dumps(value).encode())
    tmp.replace(path)

def exercise(cut, corrupt=False):
    with TemporaryDirectory() as scratch:
        fs=Path(scratch)
        manifest=fs/"series.plist"
        staged=fs/"reserved.stage"
        native=fs/"reserved.animuse"
        named=fs/"similarly-named.animuse"
        native_content=b"local original editable film"
        named.write_bytes(native_content)
        draft={"plan":"run-A","index":0,"document":"reserved.animuse",
               "digest":sha256(native_content).hexdigest(),"seed":[0,48,96,192],"story":"continuity"}
        state={"plan":"run-A","pending":draft,"delivered":[]}
        staged.write_bytes(native_content)
        write(manifest,state)
        if cut>=1:
            native.touch()
            native.write_bytes(b"edited original" if corrupt else native_content)
        if cut>=2:
            state={"plan":"run-A","pending":None,"delivered":[draft]}
            write(manifest,state)
        if cut>=3: staged.unlink()
        state=loads(manifest.read_bytes())
        before=manifest.read_bytes()
        cloud_calls=0
        if state["pending"]:
            record=state["pending"]
            if native.exists() and sha256(native.read_bytes()).hexdigest()!=record["digest"]:
                assert manifest.read_bytes()==before and native.read_bytes()==b"edited original"
                assert named.read_bytes()==native_content and cloud_calls==0
                return
            if not native.exists():
                with native.open("xb") as output:
                    output.write(staged.read_bytes())
            assert sha256(native.read_bytes()).hexdigest()==record["digest"]
            state["delivered"].append(record)
            state["pending"]=None
            write(manifest,state)
        # An episode is not replanned to recover its video once installed.
        verified=loads(manifest.read_bytes())["delivered"]
        assert len(verified)==1 and verified[0]["seed"]==[0,48,96,192]
        assert verified[0]["story"]=="continuity" and cloud_calls==0
        assert native.read_bytes()==named.read_bytes()==native_content

for crash_boundary in range(4):
    exercise(crash_boundary)
exercise(1,corrupt=True)
print("PASS persistent series source wiring and 5 independent crash/edited-document disk cases; no Swift/LLM/TTS execution.")
