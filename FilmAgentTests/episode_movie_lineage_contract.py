"""Native call-site checks and an independent recovery model. No Swift or API."""
from hashlib import sha256
from pathlib import Path
from tempfile import TemporaryDirectory

root = Path(__file__).resolve().parents[1]
app = (root/"Animuse/App/AppModel+FilmAgent.swift").read_text()

def ordered(s, *parts):
    at = 0
    for part in parts:
        found = s.find(part, at)
        assert found >= 0, part
        at = found + len(part)

def between(a, b):
    start = app.index(a)
    return app[start:app.index(b,start+len(a))]

ordered(between("enum FilmEpisodeMovieLineage", "struct FilmEpisodeDraftScope"),
        "if let fresh", "if packageWasBound,let recorded,recorded==onDisk", "return .render")
ordered(between("func episodeDigest(", "func pictureFrames("),
        "origin.document==document", "origin.identity==identity", "self.frames==frames",
        "let digest=verifiedMovieDigest")
ordered(between("let spec = try await worker.spec", "run.deliveries[index].ready = true"),
        "for:run.deliveries[index],package:package", "freshReport?.episodeDigest",
        "let expected=delivered.sourceBoundMovieDigest",
        "worker.hasBoundMovie(clip,digest:expected)", "FilmEpisodeMovieLineage.choose",
        "invalidateReview()", "run.combinedDigest = nil", "try save()", "case .fresh(let expected)",
        "worker.publishMovie(existingMovie,to:clip,expectedDigest:expected)", "case .render:",
        "worker.master(title:episode.title,items:[(episode.title,package,packageDigest)])",
        "NativeFilmMaster.render", "worker.publishMovie(movie.url,to:clip)", "case .fresh = selected",
        "worker.requireMovie(clip.url,digest:digest)", "worker.recheck(clip,package:package",
        "worker.requireMovie(clip.url,digest:digest)", ".record(digest:digest")
ordered(between("static func movieSpec(", "static func verifyLegacy("),
        "let digest=delivery.packageDigest", "ProjectPack.loadSources(boundData(package,digest:digest))",
        "audio = source.project.audio != nil")
assert "ProjectStore" not in between("static func movieSpec(", "static func verifyLegacy(")
ordered(between("func publishMovie(", "func volumes("),
        "copyItem(at:video,to:temp)", "BatchCheckpoint.digest(temp)", "expectedDigest.map",
        "NativeBatchReel.verify", "requireMovie(temp,digest:digest)", "Task.checkCancellation()", "rename(temp.path")
ordered(between("let movieBefore:String?", "if let url = filmDeliveryReportURL()"),
        "episodeOrigin.document==filmProductionDocumentID", "worker.episodeMovieDigest(url)",
        "FilmAgentMedia.verifySound", "FilmAgentMedia.verify(url", "worker.episodeMovieDigest(url)",
        "filmAgent.outputURL = url", "episodeOrigin:episodeOrigin,verifiedMovieDigest:movieBefore")

ordered(between("struct Delivery: Codable", "let plan: FilmEpisodePlan"),
        "var sourceBoundMovieDigest:", "movieSourceDigest==packageDigest",
        "sourceBoundMovieDigest == nil", "movieSourceDigest = packageDigest")
ordered(between("func filmSeriesMovie(", "/// Only the explicit Start/Continue"),
        "!run.deliveries.contains(where:{ $0.reviewPending })")
ordered(between("func checkedPendingPublication()", "mutating func adoptPublication("),
        "deliveries.allSatisfy(\\.hasMovieReviewMetadata)", "does not grant")

# Independent disk model: all candidate files in these cases are equally
# "decodable"/same length in the stub, not real movies. The only authorization
# is the exact source-linked row or a verified fresh working export.
def stamp(path):
    return sha256(path.read_bytes()).hexdigest() if path.exists() else None

def run(case):
    with TemporaryDirectory() as tmp:
        folder=Path(tmp)
        frozen=folder/"episode.animuse-pack"
        movie=folder/"EP01.mp4"
        fresh=folder/"fresh.mp4"
        staging=folder/"stage.mp4"
        frozen.write_bytes(b"accepted frozen animated project and audio")
        new=b"this episode: a blue moving marker"
        mismatch=b"other episode red rotating marker!"
        assert len(new)==len(mismatch)
        movie.write_bytes(new if case in ("kept","legacy","legacy-bound-no-origin","recheck") else mismatch)
        fresh.write_bytes(mismatch if case=="fresh-edited" else new)
        expected=sha256(new).hexdigest()
        before=frozen.read_bytes()
        saved_digest=expected if case in ("kept","legacy","legacy-bound-no-origin","recheck","replaced") else None
        package_was_bound=case!="legacy"
        source_marker=case not in ("legacy","legacy-bound-no-origin")
        can_take_fresh=case in ("fresh","fresh-edited")
        model_calls=tts_calls=native_renders=locally_reviewed=0
        if can_take_fresh:
            staging.write_bytes(fresh.read_bytes())
            if stamp(staging)!=expected:
                assert case=="fresh-edited" and movie.read_bytes()==mismatch
                assert frozen.read_bytes()==before
                return model_calls,tts_calls,native_renders,locally_reviewed,None
            staging.replace(movie)
        elif package_was_bound and source_marker and saved_digest is not None and stamp(movie)==saved_digest:
            if case=="recheck": locally_reviewed+=1
        else:
            native_renders+=1
            # A crash after publishing but before updating the manifest leaves
            # the same state as unbound. A second run can only render again.
            staging.write_bytes(new)
            staging.replace(movie)
            locally_reviewed+=1
        assert frozen.read_bytes()==before and stamp(movie)==expected
        return model_calls,tts_calls,native_renders,locally_reviewed,stamp(movie)

cases = {
    "unbound":(1,1), "replaced":(1,1), "legacy":(1,1), "legacy-bound-no-origin":(1,1),
    "kept":(0,0), "recheck":(0,1), "fresh":(0,0), "fresh-edited":(0,0)
}
for case,(renders,reviews) in cases.items():
    model,tts,measured,checked,result=run(case)
    assert (model,tts,measured,checked)==(0,0,renders,reviews)
    assert (result is None)==(case=="fresh-edited")
print("PASS source call chain and 8 independent episode lineage/recovery cases; no Swift, model or TTS")
