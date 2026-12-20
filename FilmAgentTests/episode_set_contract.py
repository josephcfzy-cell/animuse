#!/usr/bin/env python3
"""Independent reference for an exact, ordered vector set continuity record.

These checks don't execute Swift, send images, or infer native/render parity.
"""
from copy import deepcopy
from hashlib import sha256
from json import dumps


def encode(value):
    return dumps(value, ensure_ascii=False, sort_keys=True, separators=(",", ":")).encode()


def seal(series, episode, name, drawing):
    record = {"series": series, "episode": episode, "name": name, "drawing": drawing}
    return (record, sha256(encode(record)).hexdigest())


def bind(bank, series, current_episode, authored_name):
    if authored_name is None or authored_name.encode() not in bank:
        return None
    record, digest = bank[authored_name.encode()]
    if (record["series"] != series or record["episode"] >= current_episode or
            record["name"].encode() != authored_name.encode() or
            sha256(encode(record)).hexdigest() != digest):
        raise ValueError("accepted set receipt")
    return deepcopy(record["drawing"])


def freeze(bank, new):
    if any(name in bank for name in new) or len(bank) + len(new) > 24:
        raise ValueError("keep accepted origin unchanged")
    return {**bank, **new}


def refuses(call):
    try:
        call()
    except ValueError:
        return
    raise AssertionError("accepted a mismatched continuity record")


piece = {"name": "窗框", "paths": ["334455 M 0 0 L 4 0 L 4 4 Z", "223344 M 1 1 L 4 1 L 4 4 Z"],
         "foreground": True, "opacity": 53, "cutouts": ["000000 M 1 2 L 3 2 L 3 3 Z"],
         "lights": [{"path": 0, "to": "909090", "angle": 45}]}
art = {"background": "111111", "pieces": [piece, {"name": "远墙", "paths": ["222222 M 0 0 L 3 0 L 3 3 Z"]}]}
series = "serie-A"
name = "旧钟楼"
initial = seal(series, 1, name, art)
bank = {name.encode(): initial}
frozen = encode(initial)
bank2 = freeze(bank, {"林地".encode(): seal(series, 2, "林地", art)})
assert bind(bank2, series, 3, name) == art
assert bind(bank2, series, 3, "钟楼") is None
assert bind(bank2, series, 3, None) is None
assert bind(bank2, series, 3, "旧钟楼 ") is None
refuses(lambda: bind(bank2, "different-series", 3, name))
refuses(lambda: bind(bank2, series, 1, name))
refuses(lambda: freeze(bank2, bank))
# Copy-on-read: editing an episode draft does not modify the accepted bank.
copy = bind(bank2, series, 3, name)
copy["pieces"][0]["opacity"] = 95
assert encode(bank2[name.encode()]) == frozen
assert bind(bank2, series, 4, name) == art

for mutate in (
    lambda a: a.update(background="222222"),
    lambda a: a["pieces"].reverse(),
    lambda a: a["pieces"][0]["paths"].reverse(),
    lambda a: a["pieces"][0].update(foreground=False),
    lambda a: a["pieces"][0].update(opacity=54),
    lambda a: a["pieces"][0]["cutouts"].clear(),
    lambda a: a["pieces"][0]["lights"][0].update(angle=46),
):
    corrupt = deepcopy(initial)
    mutate(corrupt[0]["drawing"])
    refuses(lambda: bind({name.encode(): corrupt}, series, 3, name))

max_bank = freeze(bank, {str(i).encode(): seal(series, 2, str(i), art) for i in range(23)})
refuses(lambda: freeze(max_bank, {b"overflow": seal(series, 3, "overflow", art)}))
assert encode(max_bank[name.encode()]) == frozen
print("PASS independent set-archive model: exact origin, A→B→A, seven visual tamper cases, immutability and bound; no Swift/API.")
