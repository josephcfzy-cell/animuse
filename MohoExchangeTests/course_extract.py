#!/usr/bin/env python3
"""Select four known Lost Marble course documents from a local archive.

The upstream course is not bundled. The script does not network, run
document code, or expand member paths. Use a new output directory.
"""
import argparse
from hashlib import sha256
from pathlib import Path
from zipfile import ZipFile


DOCUMENTS = {
    "Cans.moho": (65801, "e2142a1aec70e96eb54195cf170b11a83e3601c3a94a04be58467a1cab66e8a5"),
    "Cans_physics.moho": (88572, "0dc749f49741512cb7d8b2de557e0a6335bcffca13803a0f5fb34f8c0aba2cb5"),
    "combi.moho": (91649, "7152dd3ab1bd2990fc46f8a6f15107ef669394d87421efdfe3842f0c2a137933"),
    "Kusi.moho": (91379, "4edbd0399be02cb044d57e6ea6cae6910c584c823b518f771faf6786c8a7e618"),
}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    parser.add_argument("new_directory", type=Path)
    args = parser.parse_args()
    if not (1 <= args.archive.stat().st_size <= 50_000_000):
        parser.error("archive exceeds the expected 50 MB boundary")
    checked = {}
    with ZipFile(args.archive) as source:
        for name, (length, digest) in DOCUMENTS.items():
            matches = [member for member in source.infolist() if member.filename == name]
            if len(matches) != 1 or matches[0].file_size != length or matches[0].flag_bits & 1:
                parser.error("unexpected member metadata: " + name)
            content = source.read(matches[0])
            if sha256(content).hexdigest() != digest:
                parser.error("unexpected fixture version: " + name)
            checked[name] = content
    args.new_directory.mkdir()
    for name, content in checked.items():
        with (args.new_directory / name).open("xb") as destination:
            destination.write(content)
    print("Four verified native source documents installed locally; none were run.")


if __name__ == "__main__":
    main()
