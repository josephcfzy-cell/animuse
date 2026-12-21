# Independently checked curve-particle alpha scopes

    CHROMIUM=/path/to/chromium CURVE_MATTE_PIXELS=1 bash CurveMattePixelTests/run.sh

This drives the native authoring helper, editable package save/reopen, exact HTML
and standalone SVG. It then uses the actual browser to play the exported HTML in
random seek order and read the SVG frames. Python uses a separate analytical
geometry and alpha oracle, not the Swift pose or HTML-transform payload. Tests
cover a reversed straight rail, separately aged and interleaved sprite sources,
nonzero sprite pivots, stagger, holding, recycling, a deliberately collapsed
guide, a symmetric quadratic at the 24000/1001 clock, independent hidden group
stencils, local clipping and inverted/particle recipients.

To demonstrate the collapsed-guide pixel check can fail, run pixels.py with
CURVE_MATTE_WRONG_HOLD=1 against the generated directory. It will deliberately
replay an earlier populated hold on a blank output frame and should fail.

The fixture is not a test of desktop Moho, an iPhone Metal renderer, or live
cloud AI.
