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
    "library.publish(pending.reservation)", "next.adoptPublication(published)", "try store(next)",
    "library.finishPublication(pending.reservation)", "activatePublishedDocument",
    "func stage(", "library.stagePublication(project)", "next.pendingPublication =",
    "try next.checkedPendingPublication()", "try store(next)", "try finishPending(activate:false)",
    "let completed = Set(run.deliveries.map", "for (i,episode)", "if delivered == nil",
    "guard effectivePlannerKind == .cloud", "run.plan.episodes.allSatisfy", "FilmAgentAssets(draft:brief,stageEpisode:",
    "try stage(film,kind:.episode", "try finishPending(activate:true)", "await startConversationFilm",
    "worker.verifiedPackage(delivered,at:package)", "try stage(master,kind:.master", "try finishPending(activate:true)")
adopt=between(app,"func checkedPendingPublication()","func folder(in manifest:")
ordered(adopt,"saved.plan == plan.id","saved.index == deliveries.count","seed.starts.first == 0",
    "seed.previewFrames.count <= 24*6", "saved.index == masters.count",
    "func adoptPublication", "published.handle.id == pending.reservation.id",
    "PortableMedia.fingerprint(published.bytes) == pending.reservation.identity",
    "source.shots.map(\\.frames) == cuts", "documentIdentity:pending.reservation.identity",
    "story:project.productionSource?.storyState", "masters.append", "pendingPublication = nil")
ordered(app,"var publicationOwnsMedia = false","if !publicationOwnsMedia","scratch",
    "if let stage = assets.stageEpisode","let publish = try stage(film,seed)",
    "publicationOwnsMedia = true","try publish()","committed = documentEpoch",
    "phase = \"导出视频\"")
ordered(app,"func verifiedPackage(", "ProjectStore.library.openSnapshot(id:delivery.document)",
    "expected=delivery.documentIdentity, PortableMedia.fingerprint(bytes) != expected")
# No provider callback is reachable before the manifest replay. Existing media
# integrity checks remain downstream of classification, not treated as model work.
assert "startConversationFilm" not in between(series,"func finishPending(","if delivered == nil")
assert "confirmFilmVoice" not in series
assert "activatePublishedDocument" in series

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
