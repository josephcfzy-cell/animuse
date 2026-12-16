# Live rig reference acceptance

Run `RIG_REF_PIXELS=1 RIG_REF_OUTPUT=/tmp/rig-proof bash RigReferenceTests/run.sh`
with Swift 6.2+, Python 3 with NumPy/Pillow, Node, and librsvg/Cairo available.
No credentials, online services, or private assets are used.
For the scoped group-matte cross-feature test, also set `RIG_REF_COMPOSITE=1`.
Set `RIG_REF_RIPPLE=1` to include the live-rig timeline splice via the actual preview/commit controller.

The 120-fps source puppet combines a local hierarchy, fixed point bindings,
painted bone weights, an editable Switch, one Smart Bone, embedded artwork,
and an independently timed reusable Action. Two instances have independently
placed wrappers. The program exercises source refresh, app transaction,
undo/redo, byte-preserving archived model re-opening, rejection with no
history side effect, and single-instance detachment. It leaves synthetic
artifacts for five states in the requested proof directory.

The instance-track fixture also verifies independently keyed X while the inherited Action Y remains live, bitmap layer properties, adjacent 120-fps keys, undo/redo/reset, and lossless detach.
The discrete fixture adds true editable visibility gates, stable UUID drawing remaps, same-channel action filtering, and an independently decoded stepped image/cel sequence. With ripple enabled, a separate scene holds visibility, drawing, alternate skeleton and compensated parent cuts through exact insertion and both kinds of deletion joins. It reopens the resulting packs and compares independently decoded standalone SVG before and after each splice.

The vector fixture uses a real two-shape, single-bone rigid vector with inherited point animation. It verifies private relative anchors, stable addresses through line/cubic subdivision and painter reordering, ambiguous rest geometry refusal, follow/undo, native pack reopen, and detached HTML/SVG comparisons after continuing to edit the source.

The keyed fixture tests two private anchor clocks on a shared eased source,
the authored half-frame positions and holds, nonperiodic adjacent keys,
reorder/split identity, static conversion, per-key removal, exact 29.97,
malformed data, reopen and detach. With ripple enabled it covers inserted
holds and trims on static, held and nonlinearly animated source artwork.
The analytic pixel oracle checks both sides of the moving polygon edge,
including other instances, detached playback and a subsequent source edit.

The handle fixture independently keys C1, C2 and an endpoint on one
cubic, plus the sole control of a quadratic. It exercises draft drag,
source timing, actor-file refresh, edit after reordering and splitting
elsewhere, atomic rejection of a controlled-segment split, old archive
compatibility, negative wire tests, undo, splice and offline reopen. The
pixel oracle uses uniformly spaced control X values for analytic Bézier
heights and negative controls (both swapped handles and missing offsets).
Set `RIG_REF_BROWSER=/path/to/chromium` with `RIG_REF_PIXELS=1` and Python
Playwright to additionally check browser screenshots of the same frames.

The pixel checker draws both the native standalone SVG sequence and the
shipped interactive HTML renderer out of order. It compares discrete Switch
appearance, analytic bone/weight/Smart motion, new vs old colors, and
translated offsets; it also checks exact detached-region pixels survive a
later source change. This test is not Apple Metal, iPhone, Moho desktop, or
cloud-model validation.
