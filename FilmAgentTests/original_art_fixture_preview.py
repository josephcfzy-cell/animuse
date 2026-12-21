#!/usr/bin/env python3
"""Visualize hand-authored DirectorDrawing + DirectorScenery test JSON independently.

The Swift XCTest and this script share the same JSON, not hand-tuned SVG files.
This writes a reference SVG, not an Animuse export, model output, or pixel match.
Optional PNG and image measurements use local Inkscape/Pillow only.
"""
import argparse
import collections
import html
import json
import math
import pathlib
import re
import subprocess
import os
import tempfile

ROOT = pathlib.Path(__file__).resolve().parents[1]
FIXTURE = ROOT / "NativeTests/OriginalArtAcceptanceFixtures.swift"
W, H = 1920, 1080
CONTOUR = re.compile(r"^[A-Fa-f0-9]{6} M -?[0-9]+ -?[0-9]+(?: (?:L(?: -?[0-9]+){2}|Q(?: -?[0-9]+){4}|C(?: -?[0-9]+){6})){2,36} Z$")


def fixture(name):
    source = FIXTURE.read_text(encoding="utf-8")
    match = re.search(r'static let ' + name + r' = #"""\s*(\{.*?\})\s*"""#', source, re.S)
    assert match, name
    return json.loads(match.group(1))


def pixel(color):
    return tuple(int(color[i:i + 2], 16) for i in (0, 2, 4))


def preview(character, scenery, flat=False):
    prefix = "flat" if flat else "design"
    defs, behind, foreground, actor = [], [], [], []
    group_owner = {"耳饰": "头", "衣领": "躯干", "近袖口": "近臂"}
    shapes = 0

    def face(path, light=None, cel=None):
        nonlocal shapes
        assert CONTOUR.fullmatch(path), path
        shapes += 1
        color, geometry = path.split(" ", 1)
        fill = "#" + ("546475" if flat else color)
        if not flat and (light or cel):
            aid = prefix + str(shapes)
            degrees = light["angle"] if light else cel[1]
            angle = math.radians(degrees)
            x, y = math.cos(angle) * .5, math.sin(angle) * .5
            if light:
                shade = light["to"]
                stops = [(0, color), (100, shade)]
            else:
                shade = "".join(f"{int(channel * (1 - cel[3] / 100)):02x}" for channel in pixel(color))
                stops = [(0, color), (cel[2] - .8, color), (cel[2] + .8, shade), (100, shade)]
            defs.append(f'<linearGradient id="{aid}" x1="{.5-x:.6f}" y1="{.5-y:.6f}" x2="{.5+x:.6f}" y2="{.5+y:.6f}">' +
                        "".join(f'<stop offset="{at}%" stop-color="#{ink}"/>' for at, ink in stops) + '</linearGradient>')
            fill = f"url(#{aid})"
        return f'<path fill="{fill}" d="{geometry}"/>'

    for i, row in enumerate(scenery["pieces"]):
        lights = {cue["path"]: cue for cue in row.get("lights", [])}
        box = "".join(face(path, light=lights.get(j)) for j, path in enumerate(row["paths"]))
        args = f' opacity="{row.get("opacity", 100)/100}"'
        if row.get("cutouts"):
            aid = prefix + "opening" + str(i)
            defs.append(f'<mask id="{aid}" maskUnits="userSpaceOnUse" x="0" y="0" width="{W}" height="{H}">'
                        f'<rect width="{W}" height="{H}" fill="#fff"/>' + "".join(face(path) for path in row["cutouts"]) + '</mask>')
            # A black native-cutout silhouette is an opening in both comparisons.
            if flat:
                defs[-1] = defs[-1].replace('fill="#546475"', 'fill="#000000"')
            args += f' mask="url(#{aid})"'
        dest = foreground if row.get("foreground") else behind
        dest.append(f'<g data-piece="{html.escape(row["name"])}"{args}>{box}</g>')

    by_owner = collections.defaultdict(list)
    for row in character["pieces"]:
        if row["part"] in group_owner:
            by_owner[group_owner[row["part"]]].append(row)
    for row in character["pieces"]:
        if row["part"] in group_owner:
            continue
        for layer in (row, *by_owner[row["part"]]):
            cel = layer.get("cel")
            group = "".join(face(path, cel=cel if cel and i == cel[0] else None) for i, path in enumerate(layer["paths"]))
            actor.append(f'<g data-character-piece="{html.escape(layer["part"])}">{group}</g>')

    background = "243344" if flat else scenery["background"]
    return "".join(defs), (f'<rect width="{W}" height="{H}" fill="#{background}"/>' + "".join(behind) +
            '<ellipse cx="1020" cy="875" rx="117" ry="12" fill="#172639" opacity=".65"/>' +
            '<g transform="translate(1004 873)">' + "".join(actor) + '</g>' + "".join(foreground)), shapes


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("svg",type=pathlib.Path)
    parser.add_argument("--png",type=pathlib.Path)
    args=parser.parse_args()
    charset, location=fixture("character"),fixture("scenery")
    assert len(set(x["part"] for x in charset["pieces"])) == len(charset["pieces"])
    assert [len(x["limb"]) for x in charset["pieces"] if x["part"] in ("近臂","远臂","近腿","远腿")] == [6]*4
    assert location["landmark"] in {x["name"] for x in location["pieces"] if x.get("depth") == "mid"}
    assert {x["depth"] for x in location["pieces"]} == {"far", "mid", "near"}
    assert sum(len(x.get("lights", [])) for x in location["pieces"]) == 9
    richdefs,rich,count=preview(charset,location)
    flatdefs,flat,samecount=preview(charset,location,flat=True)
    assert count==samecount
    # Keep labels out of actual source artwork and visually separate proof halves.
    svg = (f'<svg xmlns="http://www.w3.org/2000/svg" width="{W*2+24}" height="{H+90}" viewBox="0 0 {W*2+24} {H+90}">'
           f'<defs><clipPath id="panel"><rect width="{W}" height="{H}"/></clipPath>{richdefs}{flatdefs}</defs>'
           '<rect width="100%" height="100%" fill="#0c151f"/>'
           '<g fill="#f6e6cb" font-family="sans-serif" font-size="34" font-weight="600">'
           '<text x="34" y="50">Hand-authored native-schema test input</text>'
           f'<text x="{W+58}" y="50">Same contours, flattened color and lighting</text></g>'
           f'<g transform="translate(0 75)"><g clip-path="url(#panel)">{rich}</g></g>'
           f'<g transform="translate({W+24} 75)"><g clip-path="url(#panel)">{flat}</g></g></svg>')
    args.svg.write_text(svg,encoding="utf-8")
    print(f"Hand-authored original-art fixture: {len(charset['pieces'])} actor pieces, {len(location['pieces'])} scenery groups, {count} paths including cutout. SVG is independent.")
    if args.png:
        with tempfile.TemporaryDirectory(prefix="svg-preview-") as cache:
            env=dict(os.environ,XDG_CACHE_HOME=cache,XDG_CONFIG_HOME=cache)
            subprocess.run(["inkscape",str(args.svg),"--export-type=png",f"--export-filename={args.png}","--export-width=1920"],
                           check=True,env=env)
        from PIL import Image
        im=Image.open(args.png).convert("RGB")
        scale=im.width/(W*2+24)
        pair=[im.getpixel((round(x*scale),round((y+75)*scale)))
              for x,y in [(1100,903),(1100+W+24,903),(1162,421),(1162+W+24,421),(1031,481),(1031+W+24,481)]]
        delta = [sum(abs(a-b) for a,b in zip(pair[i],pair[i+1])) for i in (0,2,4)]
        assert all(d>minimum for d,minimum in zip(delta,(25,75,45))),(pair,delta)
        print("Local independent RGB witnesses (designed/flat): rain reflection",pair[:2],"lamp",pair[2:4],"face",pair[4:])


if __name__ == "__main__":
    main()
