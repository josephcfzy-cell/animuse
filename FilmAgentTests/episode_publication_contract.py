"""Local filesystem model + native source wiring. No app runtime or Swift invocation."""
from hashlib import sha256
import json
import os
from pathlib import Path
import tempfile
from uuid import uuid4

ROOT = Path(__file__).resolve().parents[1]
library = (ROOT / "Animuse/IO/DocumentLibrary.swift").read_text(encoding="utf-8")
editor = (ROOT / "Animuse/App/AppModel+Documents.swift").read_text(encoding="utf-8")
for snippet in (
    'appendingPathComponent(".animuse-publications"',
    'struct Publication: Codable, Hashable',
    'PortableMedia.fingerprint(bytes) == reservation.identity',
    'publicationByteLimit = 192 * 1024 * 1024',
    '(1...Self.publicationByteLimit).contains(value.identity.bytes),digest.count == 64',
    '(1...Self.publicationByteLimit).contains(bytes.count)',
    'count:count,limit:Self.publicationByteLimit',
    'readReceipt(files.prepared,expecting:reservation)',
    'readReceipt(files.committed,expecting:reservation)',
    'checkPublicationDirectory()',
    'fm.linkItem(at:temp,to:files.document)',
    'let project = try ProjectFile.decode(bytes)',
    'try syncWrite(JSONEncoder().encode(reservation),at:files.committed)',
    'guard !committed,let (payload,_) = try exact(files.payload)',
    'for url in [files.payload,files.prepared,files.committed]',
):
    assert snippet in library, snippet
publish = library.split("func publish(_ reservation:Publication)",1)[1].split("func finishPublication",1)[0]
finish = library.split("func finishPublication",1)[1].split("private func write",1)[0]
assert "save(" not in publish and "list()" not in publish and "safeStem(" not in publish
assert "files.document" not in finish
activate = editor.split("func activatePublishedDocument",1)[1].split("func newDocument",1)[0]
assert "docID == publication.handle.id" in activate and "matchesCurrent(publication.handle)" in activate
assert "queueCloudCopy" not in activate and "library.save" not in activate


class Conflict(Exception):
    pass


class Recipe:
    """Independent process-crash model using actual filesystem links/renames."""
    def __init__(self, root, record):
        self.root, self.record = root, record
        self.token = self.record["token"]
        self.stage = root / ".receipts" / self.token
        self.stage.mkdir(parents=True, exist_ok=True)
        self.leaf = root / (self.record["id"]+".animuse")

    @classmethod
    def stage_once(cls, root, payload):
        spec = {"id":f"episode-{uuid4().hex}", "token":uuid4().hex, "size":len(payload),
                "digest":sha256(payload).hexdigest()}
        op = cls(root, spec)
        (op.stage / "payload").write_bytes(payload)
        (op.stage / "prepared").write_text(json.dumps(spec))
        return op

    def exact(self, path):
        bytes = path.read_bytes()
        if len(bytes) != self.record["size"] or sha256(bytes).hexdigest() != self.record["digest"]:
            raise Conflict
        return bytes

    def publish(self, fail_after_link=False):
        if not (self.stage / "prepared").exists() or json.loads((self.stage / "prepared").read_bytes()) != self.record:
            raise Conflict
        committed = (self.stage / "committed").exists()
        if committed and json.loads((self.stage / "committed").read_bytes()) != self.record:
            raise Conflict
        fresh = False
        if not self.leaf.exists():
            if committed:
                raise Conflict
            scratch = self.stage / uuid4().hex
            scratch.write_bytes(self.exact(self.stage / "payload"))
            try:
                os.link(scratch,self.leaf)
                fresh = True
                if fail_after_link:
                    raise InterruptedError
            except FileExistsError:
                pass
            finally:
                scratch.unlink()
        result = self.exact(self.leaf)
        (self.stage / "committed").write_text(json.dumps(self.record))
        return result, fresh

    def finish(self):
        if not (self.stage / "committed").exists():
            raise Conflict
        for name in ("payload","prepared","committed"):
            (self.stage / name).unlink(missing_ok=True)


def reject(fn):
    try:
        fn()
    except Conflict:
        return
    raise AssertionError("conflict unexpectedly published")


with tempfile.TemporaryDirectory() as scratch:
    path = Path(scratch)
    draft = b'{"audio":"already-persisted.wav","name":"same title","project":["editable"]}'
    changed = draft.replace(b"editable",b"modified")
    first = Recipe.stage_once(path,draft)
    value = json.loads(json.dumps(first.record))  # stored independently before doc write

    # Restart before committing. Also simulate interruption after the actual
    # no-replace link and before either the native or series receipt writes.
    second = Recipe(path,value)
    try:
        second.publish(fail_after_link=True)
    except InterruptedError:
        pass
    assert second.leaf.read_bytes() == draft and not (second.stage / "committed").exists()
    third = Recipe(path,value)
    assert third.publish() == (draft,False)
    assert len(list(path.glob("*.animuse"))) == 1

    replacement = path / "editor.tmp"
    replacement.write_bytes(changed)
    os.replace(replacement,third.leaf)
    reject(third.publish)
    assert third.leaf.read_bytes() == changed
    third.finish()
    assert third.leaf.read_bytes() == changed  # cleanup cannot delete the real project
    reject(third.publish)

    missing = Recipe.stage_once(path,draft)
    assert missing.publish() == (draft,True)
    missing.leaf.unlink()
    reject(missing.publish)
    assert not missing.leaf.exists()

    collision = Recipe.stage_once(path,draft)
    collision.leaf.write_bytes(changed)
    reject(collision.publish)
    assert collision.leaf.read_bytes() == changed
    forged = {**collision.record, "id":first.record["id"]}
    reject(Recipe(path,forged).publish)
    assert third.leaf.read_bytes() == changed

    damaged = Recipe.stage_once(path,draft)
    (damaged.stage / "payload").write_bytes(changed)
    reject(damaged.publish)
    assert not damaged.leaf.exists()
print("PASS source/filesystem reference only: restart before/after link, edited/deleted/colliding docs, forged receipt, damaged staging and safe cleanup.")

# The existing packaged source cap is not the encoded document envelope.
# A maximum raw source pack incurs a 4/3 base64 expansion before wrappers.
mib = 1024 * 1024
raw = 96 * mib
base64_bytes = 4 * ((raw + 2) // 3)
with_document_json = base64_bytes + 1
assert base64_bytes == 128 * mib and with_document_json > 128 * mib
assert 1 <= with_document_json <= 192 * mib < 192 * mib + 1
assert "MediaIdentity.byteLimit" not in library
print("PASS source/envelope bounds: legal 96 MiB packed source plus JSON remains within the 192 MiB publication envelope.")
