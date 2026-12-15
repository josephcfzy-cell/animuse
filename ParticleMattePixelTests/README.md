# Independent nested particle matte proof

The test goes through the native ProjectPack reopen, HTMExport every-source-frame
and script-free StandaloneSVG delivery paths, then plays the actual documents.

    CHROMIUM=/path/to/chromium PARTICLE_MATTE_PIXELS=1 bash ParticleMattePixelTests/run.sh

The host fixture requires Swift; pixel checks additionally require Python 3 +
Playwright, NumPy and Pillow. The fixture deliberately authors translucent
moving circles rather than the stock confetti sprite. It covers typed particle
scopes, including a stamped cubic circle with independently translucent fill
and stroke: an isolated subtree with a raw stencil on the emitter, two linked
composite-alpha stages with independent raw cuts, a direct inverted vector
recipient, and particle recipients both direct and routed through member roles.
Animated emitter opacity is applied once to the union after overlapping stamps.
The oracle computes geometry and alpha without consuming any output pose data.
Frame 0 is repeated after nonmonotonic seeks and must be identical. Interior
pixels are compared to analytic alpha and premultiplied authored RGB.
The test does not certify iPhone/Metal or desktop Moho interoperability.
