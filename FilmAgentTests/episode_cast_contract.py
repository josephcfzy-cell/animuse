"""Source wiring and independent binary-plist/atomic-link gate reference.
No Swift build or native Store execution; silhouettes are fixture payload only.
"""
from dataclasses import asdict, dataclass
from hashlib import sha256
import json
import os
from pathlib import Path
import plistlib
import tempfile
from uuid import UUID, uuid4

root = Path(__file__).resolve().parents[1]
story = (root / "Animuse/App/FilmAgentStory.swift").read_text(encoding="utf-8")
docs = (root / "Animuse/IO/DocumentLibrary.swift").read_text(encoding="utf-8")
the_store = story.split("enum FilmEpisodeCastStore",1)[1].split("enum FilmSeriesContinuity",1)[0]
for token in (
    "receipt.episode == nextEpisode-1,receipt.document == document",
    "receipt.documentIdentity == publication.identity",
    "project.productionSource?.storyState == story",
    "library.publicationProject(publication)",
    "library.publicationProject(id:document,identity:receipt.documentIdentity)",
    "PortableMedia.fingerprint(result.bytes) == receipt.castIdentity",
    "row.id==actor.identity && row.name==actor.role.name && row.design==actor.role.design",
    "try anchor.validateAngle(parts,against:actor.parts)",
    "requireFrontMouths(false,in:parts)",
    ".completeFileProtection",
    'value is Data || value is Date',
    'encoder.outputFormat = .binary',
    "try fm.linkItem(at:scratch,to:leaf)",
):
    assert token in the_store, token
assert "layerName" not in the_store and "library.list(" not in the_store
assert "try exactPublicationProject(at:destination ? files.document : files.payload" in docs
assert "PortableMedia.fingerprint(bytes) == identity" in docs


@dataclass(frozen=True)
class Receipt:
    series: str
    episode: int
    document: str
    document_sha: str
    cast_sha: str
    token: str


class Conflict(Exception):
    pass


def encode(value):
    return plistlib.dumps(value,fmt=plistlib.FMT_BINARY)


def digest(value):
    return sha256(value).hexdigest()


def cast(role_id, swatch):
    def mouth(height):
        return {"color":swatch, "path":[[115,130],[129,130],[129,130+height],[115,130+height]]}
    return encode({
        "artDirection":"ink and linen",
        "actors":[{
            "role":{"name":"林舟","design":"渔夫短袄"}, "identity":role_id,
            "parts":[{"joint":"头","art":{"h":300,"bound":42}}],
            "angles":{"front":[{"joint":"头","frontMouths":[[mouth(h)] for h in (3,5,8,10)]}]},
        }],
    })


def path_for(folder, receipt):
    if UUID(folder.name) != UUID(receipt.series):
        raise Conflict
    return folder / ".episode-cast" / f"{receipt.episode}-{receipt.token}.plist"


def stage(folder, value, payload):
    leaf = path_for(folder,value)
    leaf.parent.mkdir(exist_ok=True)
    temp = leaf.with_name(uuid4().hex)
    temp.write_bytes(encode({"receipt":asdict(value),"bytes":payload}))
    try:
        os.link(temp,leaf)
    finally:
        temp.unlink()
    return leaf


def verify(folder, receipt, *, next_episode, doc, witness, story, pending=False):
    if receipt.document != doc or (not pending and next_episode != receipt.episode+1):
        raise Conflict
    try:
        sealed = plistlib.loads(path_for(folder,receipt).read_bytes())
    except (OSError, ValueError):
        raise Conflict from None
    if sealed["receipt"] != asdict(receipt) or digest(sealed["bytes"]) != receipt.cast_sha:
        raise Conflict
    if digest(witness) != receipt.document_sha or json.loads(witness)["story"] != story:
        raise Conflict
    roles = plistlib.loads(sealed["bytes"])["actors"]
    if any(not any((actor["identity"],actor["role"]["name"],actor["role"]["design"]) ==
                   (person["id"],person["name"],person["design"]) for actor in roles)
           for person in story["actors"]):
        raise Conflict
    return sealed["bytes"]


def rejects(fn):
    try:
        fn()
    except Conflict:
        return
    raise AssertionError("invalid predecessor or receipt was accepted")


with tempfile.TemporaryDirectory() as scratch:
    local = Path(scratch)
    first_series, other_series = uuid4(), uuid4()
    project_a, project_b = local / str(first_series),local / str(other_series)
    project_a.mkdir()
    project_b.mkdir()
    role_a, role_b = str(uuid4()),str(uuid4())
    accepted = {"actors":[{"id":role_a,"name":"林舟","design":"渔夫短袄"}]}
    accepted_b = {"actors":[{"id":role_b,"name":"林舟","design":"渔夫短袄"}]}
    final = json.dumps({"story":accepted,"name":"同名短片","keys":[0,1]}).encode()
    other_final = json.dumps({"story":accepted_b,"name":"同名短片","keys":[0,1]}).encode()
    local_cast,wrong_role = cast(role_a,"582E44"),cast(role_b,"44582E")
    receipt = Receipt(str(first_series),0,"doc-abc",digest(final),digest(local_cast),uuid4().hex)
    target = stage(project_a,receipt,local_cast)
    assert verify(project_a,receipt,next_episode=0,doc="doc-abc",witness=final,story=accepted,pending=True) == local_cast
    fetched = verify(project_a,receipt,next_episode=1,doc="doc-abc",witness=final,story=accepted)
    assert plistlib.loads(fetched)["actors"][0]["angles"]["front"][0]["frontMouths"][3][0]["color"] == "582E44"
    rejects(lambda: verify(project_b,receipt,next_episode=1,doc="doc-abc",witness=final,story=accepted))
    rejects(lambda: verify(project_a,receipt,next_episode=2,doc="doc-abc",witness=final,story=accepted))
    rejects(lambda: verify(project_a,receipt,next_episode=1,doc="doc-def",witness=final,story=accepted))
    rejects(lambda: verify(project_a,receipt,next_episode=1,doc="doc-abc",witness=other_final,story=accepted_b))
    edited = final.replace(b"[0, 1]",b"[0, 2]")
    rejects(lambda: verify(project_a,receipt,next_episode=1,doc="doc-abc",witness=edited,story=accepted))
    wrong_actor = Receipt(str(first_series),0,"doc-abc",digest(final),digest(wrong_role),uuid4().hex)
    stage(project_a,wrong_actor,wrong_role)
    rejects(lambda: verify(project_a,wrong_actor,next_episode=1,doc="doc-abc",witness=final,story=accepted))
    modified = encode({"receipt":asdict(receipt),"bytes":wrong_role})
    target.write_bytes(modified)
    rejects(lambda: verify(project_a,receipt,next_episode=1,doc="doc-abc",witness=final,story=accepted))
    assert target.read_bytes() == modified
print("PASS source/plist filesystem model: exact predecessor, series/leaf/digest/role isolation, immutable four-cel bank, edited/corrupt conflict.")
