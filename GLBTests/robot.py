"""Local raster fixture for the repository's Robot and Star project only.
On devices GLBExportSheet uses the native VectorRasterizer, never this utility."""
from pathlib import Path
from xml.etree import ElementTree as et
import json, math, sys, ctypes as c
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Examples" / "Cinema"))
import render

out = Path(sys.argv[1])
out.mkdir(parents=True, exist_ok=True)
render.setup('<svg><g id="cam"/></svg>', 1, 1)
rsvg, cairo = render.rsvg, render.cairo
cairo.cairo_surface_write_to_png.argtypes = [c.c_void_p, c.c_char_p]
cairo.cairo_surface_write_to_png.restype = c.c_int


def point(q):
    return f"{q['x']} {q['y']}"


def draw(layer):
    bounds = layer["bounds"]
    x, y = bounds["minX"], bounds["minY"]
    w, h = bounds["maxX"] - x, bounds["maxY"] - y
    factor = min(2, 2048 / max(w,h))
    width, height = max(1,round(w*factor)), max(1,round(h*factor))
    root = et.Element("svg", xmlns="http://www.w3.org/2000/svg", viewBox=f"{x} {y} {w} {h}",
                      width=str(width), height=str(height), preserveAspectRatio="none")
    if layer["kind"] == "text":
        t = layer["text"]
        title = et.SubElement(root, "text", {"font-family":"Noto Serif CJK SC, serif",
            "font-size":str(t["fontSize"]), "font-weight":"bold", "text-anchor":"middle",
            "x":str(x+w/2), "y":str(y+h/2+t["fontSize"]*.36), "fill":t["colorHex"],
            "stroke":t.get("strokeHex","none"), "stroke-width":"2", "paint-order":"stroke fill"})
        title.text = t["text"]
    else:
        for i,s in enumerate(layer["art"]["shapes"]):
            path = []
            for command in s["commands"]:
                kind, v = next(iter(command.items()))
                if kind in ("move","line"): path.append(("M" if kind=="move" else "L")+point(v["_0"]))
                elif kind == "quad": path.append(f'Q{point(v["control"])} {point(v["to"])}')
                elif kind == "cubic": path.append(f'C{point(v["c1"])} {point(v["c2"])} {point(v["to"])}')
                elif kind == "close": path.append("Z")
                else: raise ValueError(kind)
            fill = s["fillHex"]
            if "gradient" in s:
                g = s["gradient"]
                grad = et.SubElement(root, "linearGradient", id=f"a{i}", x1="0", y1="0", x2="0", y2="1")
                for j,key in enumerate(("fromHex","toHex")):
                    et.SubElement(grad,"stop",{"offset":str(j),"stop-color":g[key]})
                fill = f"url(#a{i})"
            et.SubElement(root, "path", {"d":" ".join(path), "fill":fill, "opacity":str(s.get("opacity",1)),
                "stroke":s.get("strokeHex","none"), "stroke-width":str(s["strokeWidth"]),
                "stroke-linejoin":"round","stroke-linecap":"round"})
    data = et.tostring(root, encoding="utf-8")
    handle = rsvg.rsvg_handle_new_from_data(data, len(data), None)
    assert handle
    surface = cairo.cairo_image_surface_create(0, width, height)
    context = cairo.cairo_create(surface)
    try:
        assert rsvg.rsvg_handle_render_document(handle, context, (c.c_double*4)(0,0,width,height), None)
        path = out / (layer["id"].upper()+".png")
        assert cairo.cairo_surface_write_to_png(surface, bytes(path)) == 0
    finally:
        cairo.cairo_destroy(context)
        cairo.cairo_surface_destroy(surface)
        render.glib.g_object_unref(handle)


fixture = json.loads(Path("Examples/Generated/Robot-and-Star.animuse").read_text(encoding="utf-8"))
for layer in fixture["layers"]:
    if layer["kind"] in ("vector","text"): draw(layer)

