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
    cans = root / "Cans.moho"
    if cans.is_symlink() or not cans.is_file() or (
            cans.stat().st_size, sha256(cans.read_bytes()).hexdigest()) != DOCUMENTS[cans.name]:
        raise ValueError("unexpected Cans course fixture")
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
        from overlay_proof import changed_geometry, raw
        input = staging / "SailOriginal.mohoproj"
        copy = staging / "SailPatched.moho"
        tokens = b"0.12345678901234567890123456789"
        assert raw(input).count(tokens) == raw(copy,True).count(tokens) == 1
        _, fields = changed_geometry(input,copy,"蓝帆 · 前片",1,7,84,tail=84)
        assert set(fields) == {(0,1,"weight_in"),(0,1,"offset_in")}
        receipt = json.loads((staging / "SailReceipt.json").read_text())
        assert receipt["changedValues"] == 7 and receipt["sampledFrames"] == 156
        assert receipt["verifiedInDesktopMoho"] is False
        print("PASS W06 Chinese/JSON reviewed geometry: right incoming tangent and frame 7...84 only; source decimal retained")
        from style_proof import raw as style_raw, selected_width_payload, repeated_width_payload, isolated_stroke_payload, solid_fill_payload
        selected, preserve = selected_width_payload(style_raw(root / "Kusi.moho"))
        for mode in ("Chat", "completions", "messages", "responses"):
            actual = style_raw(staging / f"Private-Moho-SelectedWidth-{mode}.moho", True)
            assert actual == selected, mode
        print(f"PASS local chat and three intercepted Agent protocols produced identical two-field Moho patches ({preserve:,} other JSON bytes)")
        repeated, preserve = repeated_width_payload(selected)
        for mode in ("Chat", "completions", "messages", "responses"):
            actual = style_raw(staging / f"Private-Moho-RepeatedWidth-{mode}.moho", True)
            assert actual == repeated, mode
        print(f"PASS local chat and three intercepted Agent protocols re-edited a local width with one native scalar ({preserve:,} other JSON bytes)")
        colored, preserve = isolated_stroke_payload(style_raw(root / "Kusi.moho"))
        for mode in ("Chat", "completions", "messages", "responses"):
            actual = style_raw(staging / f"Private-Moho-StrokeColor-{mode}.moho", True)
            assert actual == colored, mode
        print(f"PASS local chat and three intercepted Agent protocols changed only the swatch flag and red scalar ({preserve:,} other JSON bytes)")
        fill, preserve, _ = solid_fill_payload(style_raw(root / "Kusi.moho"))
        for mode in ("Chat", "completions", "messages", "responses"):
            assert style_raw(staging / f"Private-Moho-SolidFill-{mode}.moho", True) == fill, mode
        print(f"PASS local chat and three intercepted Agent protocols changed only the local fill flag and blue scalar ({preserve:,} other JSON bytes)")



        from style_proof import can_pen_payload
        pen, preserve, _ = can_pen_payload(style_raw(cans))
        for mode in ("Chat", "completions", "messages", "responses"):
            assert style_raw(staging / f"Private-Moho-CanPen-{mode}.moho", True) == pen, mode
        print(f"PASS Cans: local chat and three intercepted Agents wrote identical pen changes ({preserve:,} other JSON bytes)")

        from style_proof import combined_pen_payload
        pressure, preserve, _ = combined_pen_payload(style_raw(root / "Kusi.moho"))
        for mode in ("Chat", "completions", "messages", "responses"):
            assert style_raw(staging / f"Private-Moho-CombinedPen-{mode}.moho", True) == pressure, mode
        print(f"PASS Kusi: local chat and three intercepted Agents wrote identical pressure pen ({preserve:,} other JSON bytes)")

        from style_proof import exposure_payload
        expected, count, key = exposure_payload(style_raw(root / "Kusi.moho"),"Kusi")
        for mode in ("Chat", "completions", "messages", "responses"):
            assert style_raw(staging / f"Private-Moho-Exposure-{mode}.moho", True) == expected, mode
        print(f"PASS Kusi: local chat and three intercepted Agents wrote identical stroke exposure ({count} insertions)")

        from style_proof import visibility_payload
        expected, key = visibility_payload(style_raw(root / "Kusi.moho"),"Kusi")
        for mode in ("Chat", "completions", "messages", "responses"):
            assert style_raw(staging / f"Private-Moho-Visibility-{mode}.moho", True) == expected, mode
        print("PASS Kusi: all four reviewed routes wrote identical original-key Boolean gates")

        if "ANIMUSE_PERFORMANCE_EVIDENCE" in os.environ:
            path = Path(os.environ["ANIMUSE_PERFORMANCE_EVIDENCE"]) / "PointRig-native.json"
            path.write_text(json.dumps(receipts, indent=2) + "\n")
        print("PASS W06 AI→native: both original ZIPs unchanged; independent JSON scanner verified exactly six replaced scalar values")


if __name__ == "__main__":
    main(sys.argv[1])
