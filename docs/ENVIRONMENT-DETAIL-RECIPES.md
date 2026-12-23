# Native directed environment paint

This is an **optional material field on a shape or in a shot**, not a backdrop preset. The illustrator chooses the plane, light path, colours and framing, and draws the actual boat, face, building, tree or ground. An Animuse Swift function interprets a small typed recipe into local vector paint. The responding LLM does not need to write loops, generate coordinates for every fleck, or supply executable code. The output can still be an ugly composition; paint count is not an art-quality measure.

This page specifies the recipe value (the containing Free SVG group is specified at its own entry point). All nine fields are required; unknown fields are rejected. See `NativeEnvironmentDetails.instructions` for the compact, model-facing schema.

```json
{
  "id": "ferry-water",
  "kind": "reflectionRuns",
  "quad": [[200,420],[700,420],[860,800],[80,800]],
  "guide": [0.50,0.46,0.55],
  "palette": ["#284B59","#D08A56","#F6DDA0"],
  "count": 28,
  "seed": 17,
  "spread": 0.55,
  "strength": 0.8
}
```

- **id:** 1–40 ASCII characters, first `a`–`z`, remainder lowercase letters, digits or hyphens. The caller owns name collisions and the semantic group; the primitives emit no IDs and cannot shadow the source art or other recipes.
- **quad:** four clockwise corners in current canvas coordinates, far-left → far-right → near-right → near-left **in the material's local orientation**. You can rotate the plane. All four points must be within the canvas (inclusive); the ring must be strictly convex and non-crossing, all edges ≥8 px and area ≥128 px². Canvas dimensions are integers from 16 through 8192. It is not a perspective camera or a mesh: the software uses bilinear interpolation inside the artist-selected plane. Every endpoint **and control handle** is confined to that convex field. Final coordinates are rounded to 0.01 px; edge AA can affect adjacent pixels.
- **guide:** 2–6 values between 0 and 1. In evenly spaced depth rows from far to near, specify the transverse position of the light/wood/rain centre. 0 is the left edge of that row, 1 is its right edge. For example, `[0.25,0.58,0.62]` creates a turning light path; translate or tilt the quad if the local grain is oblique.
- **palette:** exactly three six-digit sRGB hex colours: shadow, body and highlight. Transparent values or resources are not accepted. `strength` scales material alpha, not the opacity of the LLM's base artwork.
- **count:** 4–64 (integer). `seed`: integer 0–1,000,000,000. `spread`: 0.05–1 of local width. `strength`: 0.05–1. Floats must be finite, with no implicit clipping of invalid inputs. A new seed changes placement within the same light, perspective and palette; the same recipe is deterministic.

| kind | Artist-directed effect | Native geometry |
|---|---|---|
| `reflectionRuns` | Shift the guide to align reflected light with a particular lamp. Split warm and cool patches on water, wet stone or slick lacquer. Far rows compress; near rows open into larger glints with irregular gaps and a light edge. | Two independent filled paths per run; no connective ribbon or raster glow. |
| `woodGrain` | Aim the quad along a rail, door, beam or board. The grain follows the guide and bends around a local knot rather than being isotropic noise. Choose close brown tones for worn wood; blue-grey flecks turn it into a dry, splintered edge. | `count` tapered curved fibres and four layered knot shapes; the recipe does not draw the beam itself. |
| `rainVeil` | Choose a skewed quad for slanting rain or an angled narrow plane in front of a light. The guide places the visible band. Short muted distant drops contrast with longer and sharper near strokes. | One tapered filled path per streak; no fixed screen-down line, motion simulation or particle layer. |

For an example wood field use `"kind":"woodGrain"`, `"quad":[[742,540],[890,588],[824,1065],[627,997]]`, `"guide":[0.42,0.56,0.51]`, `"palette":["#382E32","#815B48","#C8A276"]`. For sparse rain try `"kind":"rainVeil"`, `"quad":[[552,120],[809,140],[633,645],[370,617]]`, `"guide":[0.4,0.45]`, `"palette":["#576A74","#8FA7AD","#D4DED9"]`. Set the other fields explicitly as in the full example. These are coordinate demonstrations, not finished art, and require a sufficiently large canvas.

## Boundaries and editability

`expand(_:canvasWidth:canvasHeight:)` returns closed, inline, static `<path/>` children with only numeric path coordinates, solid fill and fill-opacity. No root, IDs, definitions, URL, references, CSS, executable elements, hidden textures, or bitmaps. The field cannot write outside its bounding geometry or modify an existing project. It is capped at 48 KiB and 200 primitives *per recipe*; actual maxima at count 64 are 128 reflection paths, 68 wood paths and 64 rain paths. Composition is subject to the group, document and native importer's existing budgets. Do not assume multiple maxed-out fields will fit into one group.

On strict import, the strokes are ordinary editable vectors, not a procedural GPU shader. A keyed parameter rebuild can legitimately change the instanced paths. Preserve the accepted semantic group to do a controlled replacement rather than reapplying to unrelated artwork. These tools do not give arbitrary 3-D lighting, semantic detection of a light source, object occlusion, wet-surface physics, time-varying rain, painterly foliage generation, paper diffusion or a guarantee of cinematic quality. Cover an occluder in normal painter order or clip in the enclosing scene.

## Reproducible engineering tests

Run `SWIFTC=/path/to/swiftc bash NativeEnvironmentDetailTests/run.sh /tmp/fresh-output` with Swift 5 mode, Python 3 + Pillow/NumPy and librsvg/Cairo. A prebuilt *matching* source probe may be supplied via `ART_PIPELINE_PROBE`. The output is transparent synthetic **material tests**, not an LLM art sample. The suite exercises strict schema rejection, seed reproduction and the budget at both endpoints; uses the ordinary native importer, file save/load and stand-alone SVG exporter; hides/restores only the named material group; measures real raster differences, placement and edge confinement. This is Linux CPU proof, not a Metal or iOS device benchmark or live model test.
