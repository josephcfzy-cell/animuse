# Local editable surface texture

The original-art block protocol accepts three additional local material brushes:
`stone-hatch`, `needle-spray`, and `dry-rake`. They describe broken facets,
tapered fans, and interrupted parallel fibres respectively. They cannot invent
a landscape, choose a composition, fetch a bitmap, or point at another layer.

```json
{"brush":"stone-hatch","points":[[20,30],[109,14],[136,31],[72,55],[26,56]],"width":16,"spacing":1.4,"angle":-21,"stroke":"#586A60","seed":73,"opacity":0.64}
```

The author gives 3–12 ordered vertices of one strictly convex patch, the mark
length (4–128 native canvas pixels), spacing/length ratio (0.45–3), clockwise
direction, local seed, RGB pigment and opacity. Divide concave forms into
several faces. The direction is uniform per patch: successive patches can
follow a changing surface tangent. Width/spacing never silently expand a large
region: a projected grid above 256 candidate cells or a mark above 8,192
generated commands is rejected. Existing master/block budgets apply as well.
The expansion clips each tapered polygon to the authored region and emits one
ordinary filled vector drawing per cell, with explicit line/close commands.
No extra renderer effect, detached overlay layer, random image or raster stamp
is needed; native point editing, save/reopen and atomic block retakes still
work as before. Nearly collinear, crossed, concave or out-of-canvas-budget
regions fail closed. A source sidecar stores the recipe, not an
editable connection between arbitrary manual point edits and the recipe.

To run the portable checks with Swift 6.x:

```sh
SURFACE_PIXELS=1 bash SurfaceTextureTests/run.sh
```

Python, NumPy, librsvg and Cairo are required by the optional independent
pixel oracle. It compares the loaded native SVG export with the declared
footprint; reproducibility, angle/seed/density changes and noninterference
are measured. No original art, online model or device build is needed.
