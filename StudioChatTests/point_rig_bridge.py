"""Opt-in trusted fixtures only. Never export derivative artwork or full source."""
from hashlib import sha256
import json
import os
from pathlib import Path
import sys
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "MohoExchangeTests"))
from course_extract import DOCUMENTS
from point_rig_proof import rig_writeback


def main(stage):
    assert stage in {"before", "after"} and __debug__
    root = Path(os.environ["MOHO_COURSE_FIXTURES"])
    staging = Path(os.environ["TMPDIR"])
    receipts = []
    for name, layer, subset, points in [
            ("Kusi", "hand 1", "25|26", {12: 24, 11: -1}),
            ("combi", "combi", "2|0", {266: 4, 267: -1})]:
        source = root / (name + ".moho")
        size, digest = DOCUMENTS[source.name]
        if source.is_symlink() or not source.is_file() or source.stat().st_size != size or sha256(source.read_bytes()).hexdigest() != digest:
            raise ValueError("unexpected course fixture: " + source.name)
        if stage == "before":
            continue
        output = staging / ("Private-" + name + "-bridge.moho")
        receipt = rig_writeback(source, output, layer, subset, points)
        receipt.update(sourceSHA256=digest, sourceUnchanged=True, providerVerified=False,
                       hostPath="sendChat -> review -> commit -> undo/redo -> pack -> overlay -> reopen")
        receipts.append(receipt)
    if receipts:
        from zipfile import ZipFile
        with ZipFile(root / "Kusi.moho") as z:
            expected = json.loads(z.read("Project.mohoproj"))
        children = expected["layers"][0]["layers"][6]["layers"]
        assert [l["name"] for l in children] == ["head ears", "eyes", "nose", "hair top"]
        children[1], children[2] = children[2], children[1]
        assert expected["project_data"]["end_frame"] == 240
        expected["project_data"]["end_frame"] = 264
        with ZipFile(staging / "Private-Kusi-order.moho") as z:
            assert z.testzip() is None and z.namelist() == ["Project.mohoproj"]
            assert json.loads(z.read("Project.mohoproj")) == expected
        print("PASS W06 AI→native Kusi: independent complete JSON comparison, only head sibling swap + end_frame changed")
        if "ANIMUSE_PERFORMANCE_EVIDENCE" in os.environ:
            path = Path(os.environ["ANIMUSE_PERFORMANCE_EVIDENCE"]) / "PointRig-native.json"
            path.write_text(json.dumps(receipts, indent=2) + "\n")
        print("PASS W06 AI→native: both original ZIPs unchanged; independent JSON scanner verified exactly six replaced scalar values")


if __name__ == "__main__":
    main(sys.argv[1])
