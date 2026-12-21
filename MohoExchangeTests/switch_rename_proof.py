#!/usr/bin/env python3
"""Verify raw public source channels, and optionally prepare local native fixtures.

This is an independent lexical/data oracle, not Swift or desktop Moho.
Third-party projects are loaded from a supplied local folder, not distributed.
"""
import argparse
import hashlib
import json
from pathlib import Path
import re
from zipfile import ZipFile, ZIP_DEFLATED

SOURCES = {
    "ayman.moho": "b65c68879803ba577904bd3c39c6085b3f378a69410eb481bc410c6ab1fd7ed8",
    "methynix_advert.moho": "e4e4d7ecf1dab8750949913e254e60110ad1d9f11db391b4a8c60b52cdddf864",
    "ep02_sc01_open_loop_hook.moho": "6c00d0ec63635d8431729071c3acaea974c0d19309915fe5add01784ac0d686c",
}
NAME = "Project.mohoproj"
L = "layers"
AY = (L, 1, L, 6, L, 3)
AD = (L, 0, L, 1, L, 4, L, 2)
decoder = json.JSONDecoder()


def source(folder, name, *, raw_limit=32*1048576):
    path = folder / name
    assert 1 <= path.stat().st_size <= 32*1048576
    assert hashlib.sha256(path.read_bytes()).hexdigest() == SOURCES[name], name
    with ZipFile(path) as z:
        assert z.getinfo(NAME).file_size <= raw_limit
        return z.read(NAME).decode("utf-8")


def object_at(o, path):
    for part in path:
        o = o[part]
    return o


def lexeme_at(raw, path, offset=0):
    """Find exact source token spans, independent of the Swift JSON scanner."""
    pos = offset
    space = re.compile(r"\s*")
    for element in path:
        pos = space.match(raw, pos).end()+1
        while True:
            pos = space.match(raw, pos).end()
            if isinstance(element, str):
                key, end = decoder.raw_decode(raw, pos)
                pos = space.match(raw, end).end()+1
                pos = space.match(raw, pos).end()
                found = key == element
            else:
                found = element == 0
                element -= 1
            if found:
                break
            _, pos = decoder.raw_decode(raw, pos)
            pos = space.match(raw, pos).end()
            assert raw[pos] == ","
            pos += 1
    pos = space.match(raw, pos).end()
    _, end = decoder.raw_decode(raw, pos)
    return pos, end


def patch(raw, changes):
    spans = [(lexeme_at(raw, path), json.dumps(new, ensure_ascii=False)) for path, new in changes]
    for (lo, hi), value in sorted(spans, reverse=True):
        raw = raw[:lo] + value + raw[hi:]
    return raw, spans


def entries(doc, path):
    group = object_at(doc, path)
    assert group["type"] == "SwitchLayer"
    names = [c["name"] for c in group[L]]
    ids = [c["uuid"] for c in group[L]]
    assert len(set(names)) == len(names) == len(ids)
    tape = group["switch_keys"]
    assert tape["type"] == "String" and tape["ref"] is False and tape["mute"] is False
    return names, ids, tape


def exposed(names, ids, tape, start, end):
    # Independent discrete selector on source rates; compare child UUIDs,
    # not labels, at the center and each preceding/interior half-frame.
    labels = dict(zip(names, ids))
    out = []
    for ray in range(2*start, 2*end+2):
        selected = names[0]
        for f, v in zip(tape["when"], tape["val"]):
            if f*2 > ray:
                break
            if v:
                selected = v
        out.append(labels[selected])
    return out


def reference(raw, path, old, new):
    original = json.loads(raw)
    names, ids, old_tape = entries(original, path)
    assert "actions" not in old_tape
    indices = [i for i, name in enumerate(old_tape["val"]) if name.encode() == old.encode()]
    updates = [(path+(L, names.index(old), "name"), new)]
    updates.extend((path+("switch_keys", "val", i), new) for i in indices)
    rendered, spans = patch(raw, updates)
    assert len({r[0] for r in spans}) == len(updates)
    tail = len(raw.encode())-sum(len(raw[a:b].encode()) for (a,b), _ in spans)
    # Reversing exact paths must restore every original UTF-8 byte, which
    # independently checks both replacement scope and dormant token order.
    reversed_raw, _ = patch(rendered, [(key, old) for key, _ in updates])
    assert reversed_raw == raw
    changed = json.loads(rendered)
    replay_names, replay_ids, replay = entries(changed, path)
    assert replay_ids == ids and replay["when"] == old_tape["when"] and replay["interp"] == old_tape["interp"]
    start, end = [original["project_data"][k] for k in ("start_frame", "end_frame")]
    assert exposed(names, ids, old_tape, start, end) == exposed(replay_names, ids, replay, start, end)
    return rendered, len(updates), end-start+1, tail


def write_zip(out, content):
    with ZipFile(out, "x", compression=ZIP_DEFLATED) as z:
        z.writestr(NAME, content.encode())
        z.writestr("UnmodifiedNote.txt", b"Opaque preserved resource\n", compress_type=0)
        z.writestr("preview.jpg", b"test stale preview")
        z.comment = b"Animuse fixture - preserved comment"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source_folder", type=Path)
    parser.add_argument("--write-fixtures", type=Path)
    args = parser.parse_args()
    repo = Path(__file__).resolve().parents[1]
    swift = (repo/"Animuse/IO/MohoOverlay.swift").read_text()
    branch = swift.split("private func renameDirectSwitchDrawing",1)[1].split("private func prepare(",1)[0]
    for token in (
        "onlyName==new", "original==after.layer(parent)", "Self.off(raw[\"switch_interpolation\"])",
        "Self.off(raw[\"frame_by_frame\"])", "Self.independent(raw)", "Self.staticOrder(raw)",
        'Set(tape.keys).isSubset(of:["type","ref","mute","when","val","interp"])',
        "before.actionList.contains", "try isolatedSwitchName", "let watched=Set([old,new])",
        'path.last != "layer_ref_uuid"', "values[j].utf8.elementsEqual(old.name.utf8)",
        "try splice.replace(valuePath+[String(j)],new.name)", "try splice.replace(namePath,new.name)",
        "Self.clean(group.anim.switchIndex)==expected", "group.childIDs==ids",
    ):
        assert token in branch, token
    assert "try renameDirectSwitchDrawing(&before,after,doc)" in swift
    assert "try MohoExchange.replacingProject(in:bytes,before:json,after:result)" in swift

    ayman = source(args.source_folder, "ayman.moho")
    new_ayman, fields, frames, retained = reference(ayman, AY, "close", "Quiet_Close")
    assert fields == 2 and frames == 240
    print(f"full Ayman v1043: {fields} fields, {frames} pictures, {retained} original UTF-8 bytes retained")

    advert = source(args.source_folder, "methynix_advert.moho")
    assert len(advert.encode()) == 29_873_336 > 16*1048576
    lo, hi = lexeme_at(advert, AD)
    eyes = advert[lo:hi]
    assert len(eyes.encode()) < 1_048_576
    n, ids, original_tape = entries({L:[json.loads(eyes)]}, (L,0))
    assert n == ["open","open_smile","closed_blink"]
    assert original_tape["when"] == [0,42,45,108,111,168,171,258,261]
    assert {r["im"] for r in original_tape["interp"]} == {0,1}
    native_project = json.loads(advert)
    # This is a bounded derivative with original subtree bytes, not the
    # full 29.9MB project. Shorten the fixture play range to keep F171,258,261
    # as genuine dormant native entries; never re-encode the subtree.
    shell = {k:native_project[k] for k in ("mime_type","major_version","version","project_data","styles")}
    shell["project_data"]["start_frame"] = 1
    shell["project_data"]["end_frame"] = 120
    sub = json.dumps(shell, ensure_ascii=False, separators=(",",":"))[:-1]+',"layers":['+eyes+']}'
    new_sub, fields, frames, retained = reference(sub, (L,0), "open", "Open_Night")
    assert fields == 5 and frames == 120
    assert entries(json.loads(new_sub), (L,0))[2]["val"][6] == "Open_Night"
    print(f"real Eyes_Switch extracted verbatim: {len(eyes.encode())} bytes, nine values, {fields} fields, {frames} pictures, {retained} bytes retained")
    ep02=source(args.source_folder,"ep02_sc01_open_loop_hook.moho")
    def switches(rows):
        for row in rows:
            if row["type"]=="SwitchLayer":
                yield row
            yield from switches(row.get(L,[]))
    negative = [(r["name"],len(r["switch_keys"]["val"])) for r in switches(json.loads(ep02)[L]) if r["switch_keys"].get("actions")]
    assert negative == [("Mouth_Switch",57)]
    print("action-bearing public source: 57 native main values plus String action data, rejected by the strict field grammar")
    if args.write_fixtures:
        args.write_fixtures.mkdir()
        (args.write_fixtures/"ayman.moho").write_bytes((args.source_folder/"ayman.moho").read_bytes())
        (args.write_fixtures/"ep02_sc01_open_loop_hook.moho").write_bytes((args.source_folder/"ep02_sc01_open_loop_hook.moho").read_bytes())
        write_zip(args.write_fixtures/"AymanRenameReference.moho",new_ayman)
        write_zip(args.write_fixtures/"CircleEyesExcerpt.moho",sub)
        write_zip(args.write_fixtures/"CircleEyesReference.moho",new_sub)
        reopened=json.loads(sub)
        reopened["unknown_name_consumer"]={"opaque":["open"]}
        write_zip(args.write_fixtures/"CircleEyesUnknownConsumer.moho",json.dumps(reopened))
        reopened.pop("unknown_name_consumer")
        reopened[L][0]["switch_data"]="never-open-this-lipsync.dat"
        write_zip(args.write_fixtures/"CircleEyesExternal.moho",json.dumps(reopened))
        print("Local fixtures written without executing or redistributing vendor files.")


if __name__ == "__main__":
    main()
