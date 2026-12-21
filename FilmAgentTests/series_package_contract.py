"""Independent native-package fixtures and source wiring. Does not execute Swift or iOS."""
from hashlib import sha256
from io import BytesIO
import json
from pathlib import Path
from zipfile import ZipFile, ZIP_STORED, ZIP_DEFLATED, BadZipFile
from warnings import catch_warnings, simplefilter

root = Path(__file__).resolve().parents[1]
app = (root / "Animuse/App/AppModel+FilmAgent.swift").read_text()
ui = (root / "Animuse/UI/ChatView.swift").read_text()
codec = (root / "Animuse/Core/ZipReader.swift").read_text()
tests = (root / "NativeTests/ProductionAgentTests.swift").read_text()


def ordered(text, *keys):
    pos = 0
    for key in keys:
        pos = text.index(key, pos) + len(key)


ordered(app, "let digest = try await worker.verifiedPackage", "run.deliveries[index].packageDigest = digest",
        "invalidateReview()", "try save()", "worker.hasBoundMovie", "delivered.matchesReview",
        "try await worker.recheck", "run.deliveries[index].ready = true", "let packages = try", "worker.volumes(packages)")
ordered(app, "if let expected = delivery.packageDigest", "try verifiedFile(file,digest:expected)", "return expected",
        "if let attrs", "try verifyLegacy(bytes,project:source()", "try verifiedFile(file,digest:before)", "return before",
        "guard delivery.packageHold != true, !delivery.ready, delivery.movieDigest == nil", "try ProjectPack.save",
        "try BatchCheckpoint.digest(staged)", "try fm.moveItem")
ordered(app, "let memberNames = try ProjectPack.storedMemberNames", "let pack = try ProjectPack.loadSources",
        "guard pack.project == project", "try compare(audio,master)", "try compare(data,name)", "memberNames == expected")
ordered(codec, "static func storedMemberNames", "byteLimit).contains(data.count)", "memberLimit).contains(n)",
        "size <= remaining", "names.insert(name).inserted", "remaining -= size", "return names", "memberLimit:32")
assert "FilmSeriesPackageReceipt.boundData(package" in app and "PortableMedia.fingerprint(source.pack).sha256 == digest" in app
assert "ready && packageDigest != nil && movieDigest != nil" in app
assert "!hasMovieReviewMetadata || sourceBoundMovieDigest == nil" in app
assert ui.count("ShareLink(item:ReviewedSeriesArtifact(") == 3
assert "Task.detached(priority:.utility)" in ui and "FilmSeriesPackageReceipt.shareSnapshot(" in ui
assert "func testSeriesEditablePackageBindingAndLegacyMigration()" in tests


def write(items, method=ZIP_STORED):
    output = BytesIO()
    with catch_warnings():
        simplefilter("ignore", UserWarning)
        with ZipFile(output, "w", method) as z:
            for name, data in items:
                z.writestr(name, data)
    return output.getvalue()


def migrate(raw, expected_project, expected_audio, budget=192*1024*1024, count=66):
    if not 22 <= len(raw) <= budget:
        return False
    try:
        with ZipFile(BytesIO(raw)) as z:
            table = z.infolist()
            if not 1 <= len(table) <= count or sum(v.file_size for v in table) > len(raw):
                return False
            if (len(set(z.namelist())) != len(table) or
                set(z.namelist()) != {"project.json", *expected_audio} or
                any(v.compress_type != ZIP_STORED or not v.file_size for v in table)):
                return False
            return json.loads(z.read("project.json")) == expected_project and all(
                z.read(name) == value for name, value in expected_audio.items())
    except (BadZipFile, KeyError, ValueError, OSError):
        return False


cases = 0
files = sorted((root / "Examples").rglob("*.animuse-pack"))
assert files
for file in files:
    raw = file.read_bytes()
    with ZipFile(file) as z:
        project = json.loads(z.read("project.json"))
        audio = {n:z.read(n) for n in z.namelist() if n != "project.json"}
    assert migrate(raw, project, audio)
    cases += 1
    wrong = {**project, "name":project.get("name","")+"x"}
    assert not migrate(raw, wrong, audio)
    cases += 1
    assert not migrate(raw[:len(raw)//2],project,audio)
    cases += 1

project = {"name":"第1集","layers":[{"id":"head"}],"audio":{"fileName":"voice.wav"}}
j = json.dumps(project,ensure_ascii=False).encode()
tracks = {"audio/voice.wav":b"voices:a", "mixer/music.wav":b"music:b"}
entries = [("project.json",j), *tracks.items()]
raw = write(entries)
assert migrate(raw, project, tracks); cases+=1
for bad in [
    write(entries[0:2]), write(entries+[("project.json",j)]), write(entries+[("mixer/extra.wav",b"wrong")]),
    write(entries, ZIP_DEFLATED), write([("project.json",j),("audio/voice.wav",b"voices:b"),entries[-1]]),
    write([*entries[:2],("mixer/music.wav",b"music:a")]),
    raw.replace(b"music:b",b"music:c"), raw[:20], b"not empty",
]:
    assert not migrate(bad, project, tracks)
    cases += 1
assert not migrate(raw,project,tracks,budget=len(raw)-1); cases+=1
assert not migrate(raw,project,tracks,count=len(entries)-1); cases+=1
reordered = write(list(reversed(entries)))
assert migrate(reordered,project,tracks) and sha256(raw).digest() != sha256(reordered).digest()
cases+=1
print(f"{cases} independent package scenarios; {len(files)} checked-in native archives; source wiring checked. No Swift/iOS execution.")
