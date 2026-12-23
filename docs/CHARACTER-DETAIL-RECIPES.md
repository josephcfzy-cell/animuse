# Native character detail recipes

These are **local, deterministic drawing tools**, not an image-generation service, a library of hairstyles, a model-side drawing script, or a test image. The illustrator (human or LLM) supplies an already-designed contour, its position and widths, three colors, and a choice of process. Animuse computes subordinate vector geometry in Swift. A fresh seed changes secondary marks, not the authored guide.

## Wire format

The required keys below describe **one** recipe, not a complete response envelope. Unknown keys, executable fields and unknown process names are rejected. No paths, URLs or XML in a recipe. See the app's current group-request contract for how to place a recipe within an artwork response. `NativeCharacterDetails.instructions` is the runtime prompt fragment.

| Field | Meaning |
|---|---|
| `id` | Required lowercase ASCII key matching `[a-z][a-z0-9-]{0,39}`. The owner of the illustration namespace checks uniqueness when composing groups. The expander inserts **no element IDs** of its own. |
| `kind` | Required: `hairLock`, `clothFold`, `stitchedSeam`, or `fabricWeave`. |
| `guide` | Exactly four `[x,y]` pairs in actual **canvas pixels**, cubic Bézier start, control 1, control 2, end. Each control must be in the region. At least 8 px of sampled arc length. Give both endpoints a direction and avoid singular or tight bends. |
| `widths` | Three **full** widths in px at the start, half traveled length, and end. Range 0…192, middle at least 2. Smoothly interpolated with respect to approximated traveled distance, not raw Bézier parameter. Zero endpoints make tapered tips. |
| `region` | Four values `[left,top,width,height]` wholly inside the canvas, width/height ≥1. This is a hard registration limit, **not** a request to silently crop. Supply enough margin (normally half the largest width). |
| `palette` | Exactly three hexadecimal six-digit RGB strings, in dark/body/light order. Design these relative to the rest of the artwork. Other SVG paint syntax and URLs are not accepted. |
| `density` | Integer 2…32. Number of primary filaments for a lock or stitches for a seam; number of weft picks for an open weave; gentle sublinear control of supporting compression folds. Do not use maximum density by default. |
| `seed` | Unsigned 32-bit integer (0…4294967295), not a prompt, expression or program. Exact repeatable native variation. |
| `lightSide` | Optional integer `-1` (default) or `1`, multiplied by the unit normal `[-dy,dx]`. Sets the lit side of lock sheen, fold relief, seam piping and the strength of the thread picks on each side of the weave. |
| `opacity` | Optional 0.05…1 inclusive (default 1). Scales each generated paint's own opacity; does not change geometry. Omit unused keys rather than setting them to null. |

**Hair lock** (intentional fringe tip, not a complete portrait):

```json
{"id":"wet-fringe","kind":"hairLock","guide":[[151,112],[155,138],[136,182],[141,207]],"widths":[4,17,1],"region":[112,83,76,150],"palette":["#263547","#566B78","#A6B8BE"],"density":7,"seed":23}
```

**A cuff seam** (one directed textile detail; swap the kind to test an open weave on the same artist-authored guide):

```json
{"id":"cuff-hem","kind":"stitchedSeam","guide":[[260,400],[274,421],[300,433],[327,434]],"widths":[6,12,7],"region":[246,386,100,70],"palette":["#383642","#706573","#B6ABA4"],"density":9,"seed":3,"lightSide":1,"opacity":0.84}
```

## How the marks behave

- **Hair:** root-to-tip silhouette, lit body, clumped curved dark/light filaments, and partial sheen ribbons within those clumps. The full lock is painted; use it for a designed region of hair, not as a transparent pass on skin. A second nearby lock should have its own curve and width hierarchy.
- **Fold:** an opaque or semiopaque cloth band, separate occlusion and lit ridges, then short subordinate compressed ridges that grow out of the same curve. It is not a draping simulator.
- **Seam:** a narrow tonal valley and piping plus individually editable stitch shadow/thread shapes, spaced along approximated traveled distance on the guide.
- **Weave:** open, subordinate directional warp and slightly bowed weft picks. Gaps interrupt weft at alternating crossings. The underlying piece shows through. This does not UV-map a textile over an arbitrary garment.

The local expansion returns only static, filled `<path>` elements. No script, image, external asset, mask, filter, synthetic model call or web renderer is used. All splines and closing lines stay inside the convex named registration rectangle. Coordinates rounded to 0.01 px and opacity to 0.01 are checked after quantization; exact zero-area/transparent marks are refused. All-or-nothing failures leave previously accepted artwork unchanged at the transaction boundary. Per recipe: ≤128 paths and ≤52 KiB of expanded SVG; the owner's stricter limits on the combined group and project also apply. Region containment is not clipping to a face or garment silhouette, and a sampled curvature guard is not collision detection between nearby locks. Use explicit artist layer order and register guides away from protected negative space.

For checks, run `NativeCharacterDetailTests/run.sh` (CPU geometry and validation) and `NativeCharacterDetailTests/editable.sh` (actual strict SVGScene, native project save/reopen, isolated control and paint edit). Set `SWIFTC` if Swift is not on PATH. These tests establish structure, geometry and editability, not cinematic quality on a phone or with a particular remote provider.
