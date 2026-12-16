"""Independently verify Workspace.swift's reviewed C1 track in three saved ZIPs."""

import argparse
import json
from pathlib import Path
import zipfile


def read_stage(folder, token, tools):
    filename, = folder.glob(f"*-{token}.animuse-pack")
    receipt = json.loads(filename.with_suffix(".receipt.json").read_text())
    assert receipt["tools"] == tools and receipt["state"] == "committed_in_document"
    assert not receipt["fileWritten"] and not receipt["boneDelta"] and not receipt["layerDelta"]
    with zipfile.ZipFile(filename) as archive:
        assert archive.testzip() is None
        project = json.loads(archive.read("project.json"))

    rig, = [x for x in project["linkedScenes"] if x["sourceID"].startswith("animuse-local-rig-")]
    layers = {layer["id"]: layer for layer in project["layers"]}
    mapping = dict(zip(rig["layers"][::2], rig["layers"][1::2]))
    source, = [layers[k] for k in mapping if layers[k]["name"] == "狐爪"]
    return project, source, layers[mapping[source["id"]]], rig.get("rigPointOverrides", [])


def cubic(positions, segment, t, axis):
    # First command is move; each following cubic stores [endpoint, C2, C1].
    # The next cubic starts at the previous endpoint, never the previous C1.
    start = positions[3 * segment - 2 if segment else 0][axis]
    end, c2, c1 = [positions[3 * segment + i][axis] for i in (1, 2, 3)]
    u = 1 - t
    return u**3 * start + 3 * u * u * t * c1 + 3 * u * t * t * c2 + t**3 * end


def verify(folder):
    before, source, copy, prior = read_stage(folder, "rig-point-follow", ["link_rig_point_follow"])
    during, same, edited, active = read_stage(folder, "rig-cubic-keys", ["link_rig_point_key"] * 3)
    after, final, reset, remaining = read_stage(folder, "rig-cubic-follow", ["link_rig_point_follow"])
    assert source == same == final and copy == reset and not prior and not remaining
    assert before["bones"] == during["bones"] == after["bones"]
    assert before["layers"] == after["layers"]
    assert [x for x in before["layers"] if x["id"] != copy["id"]] == [
        x for x in during["layers"] if x["id"] != copy["id"]
    ]

    row, = active
    assert row["source"] == source["id"]
    assert set(row["address"]) == {"controlOut", "contour"} and row["address"]["controlOut"] == 1
    timeline = [(0, 0, 0), (0.5, 8, -4), (1, -4, 8), (1.5, 0, 0)]
    assert [(k["time"], k["value"]["x"], k["value"]["y"]) for k in row["keys"]] == timeline
    assert len({k["id"] for k in row["keys"]}) == 4

    commands = source["art"]["shapes"][0]["commands"]
    rest = [commands[0]["move"]["_0"]] + [
        cmd["cubic"][k] for cmd in commands[1:-1] for k in ("to", "c2", "c1")
    ]
    keys = edited["pointAnimation"]["keys"]
    assert len(rest) == 13 and len(keys) == 4
    for item, (time, dx, dy) in zip(keys, timeline):
        assert len(item["positions"]) == len(rest) and item["time"] == time
        assert item["easing"] == "linear" and not item["hold"]
        for j, (local, proposed) in enumerate(zip(rest, item["positions"])):
            assert abs(proposed["x"] - local["x"] - (dx if j == 3 else 0)) < 1e-8
            assert abs(proposed["y"] - local["y"] - (dy if j == 3 else 0)) < 1e-8

    # Compare with the independently known Bernstein basis contribution of C1.
    worst = 0
    for frame in range(49):
        k = min(frame // 12, 2)
        r = min(1, (frame - 12 * k) / 12)
        delta = [v * (1 - r) + w * r for v, w in zip(timeline[k][1:], timeline[k + 1][1:])]
        pose = [
            {axis: p[axis] * (1 - r) + q[axis] * r for axis in "xy"}
            for p, q in zip(keys[k]["positions"], keys[k + 1]["positions"])
        ]
        for segment in range(4):
            for i in range(101):
                t = i / 100
                for axis, shift in zip("xy", delta):
                    expected = cubic(rest, segment, t, axis)
                    if segment == 0:
                        expected += 3 * (1 - t)**2 * t * shift
                    worst = max(worst, abs(cubic(pose, segment, t, axis) - expected))
    assert worst < 1e-8
    print(f"PASS 3 ZIPs and receipts, source/restore and 19,796 local curve samples; peak error {worst:.3g} px")


if __name__ == "__main__":
    if not __debug__:
        raise SystemExit("Run without -O to enable the assertions.")
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("evidence", type=Path, help="ANIMUSE_WORKSPACE_EVIDENCE from StudioChatTests")
    verify(parser.parse_args().evidence)
