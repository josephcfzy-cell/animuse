# Editable artwork pipeline tests

These are **structural and fidelity tests**, not a gallery, API-model test or evidence of artistic quality.
No private artwork, HTTP calls, assets, or credentials are required or bundled. No IPA is built.

Requires Bash, Swift 6.x (Swift 5 language mode) and, for the independent pixel checks,
Python 3 with NumPy, librsvg and Cairo. Run at the repository root:

    work=$(mktemp -d)
    ArtPipelineTests/build-probe.sh "$work/probe"
    "$work/probe" --protocol
    python3 -B ArtPipelineTests/fixture.py "$work/source.svg"
    mkdir "$work/edit"
    "$work/probe" "$work/source.svg" "$work/edit" 320 240 detail accept
    python3 -B ArtPipelineTests/pixels.py "$work/source.svg" "$work/edit" 320 240 detail
    python3 -B ArtPipelineTests/stroke_regions.py "$work/source.svg" "$work/edit/reopened.svg" 320 240
    python3 -B ArtPipelineTests/oracle_selftest.py

For a separately owned, trusted, self-contained static SVG, substitute its absolute file
path, original canvas width/height, and a visibly effective group id in the last two
probe/comparison steps. No input is modified. Always use a newly created, empty output
directory outside the repository; the generated native project and three SVG exports may
carry all the source's confidential geometry. Do not add them to this repository.

* **Producer import:** runs the production strict SVG importer; requires editable vectors,
  saves + reopens native JSON, keyframes opacity on precisely one semantic group, checks
  all other layer values and IDs, and exports the original, locally hidden and restored stills.
  `reject` mode instead expects zero imported layers with a bit-for-value unchanged document.
* **Appearance oracle:** on the same little-endian librsvg/Cairo backend, compares the original
  source versus native standalone SVG after project reopen, and a directly edited source versus
  the corresponding native keyframe. The editing footprint needs IoU ≥0.90 (per-pixel channel
  delta >8), with at least 12 changed pixels. At both exposures global mean absolute BGRA error
  must be ≤2/255 and ≤2% of pixels may have max-channel error >32/255. The original localized
  edit region has a stricter independent mean error limit of 8/255; restoration is pixel exact
  against the native first exposure. An extra oracle erases directly declared gradient strokes
  and dashed strokes in the source, independently identifies their distinguishable visible
  pixels (max-channel difference above 16/255), and limits each class to 8/255 mean error,
  so an otherwise matching portrait cannot hide missing trim. CPU-only; does not establish Metal/iPhone fidelity.
* **Semantic mark protocol:** three deliberately synthetic examples (cel/line, contrast ink,
  and ink wash) exercise geometry, strokes, brush pressure, clipping and gradients. Tests replace
  one assigned block, save/reopen both the sidecar and the ordinary project, and check neighbor
  and mask identity/geometry. A replacement with a bad final mark and two scope violations must
  leave the whole previously accepted artwork untouched. These are not AI-produced drawings,
  genre classifiers, or proof that any specific model can draw cinematic-quality anime.

Optional build overrides `SWIFTC`, `ENGINE_ROOT` and `NATIVE_ART_SOURCE` permit isolated
comparison of two source revisions without copying any original art into either checkout.
