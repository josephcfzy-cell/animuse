#include <metal_stdlib>
using namespace metal;

// The sheet is an isolated premultiplied texture (matching the legacy depth
// pipeline). Accumulate BOTH colour and coverage. Sampling -offset here
// translates the point response by +offset as in SVG feOffset.
kernel void cine_iris_gather(texture2d<float, access::sample> source [[texture(0)]],
                             texture2d<float, access::write> output [[texture(1)]],
                             constant float2 *taps [[buffer(0)]],
                             constant uint& count [[buffer(1)]],
                             uint2 pixel [[thread_position_in_grid]]) {
    if (pixel.x >= output.get_width() || pixel.y >= output.get_height()) return;
    constexpr sampler pupil(coord::pixel, address::clamp_to_zero, filter::linear);
    float2 p = float2(pixel) + 0.5f;
    float4 c = 0;
    for (uint i = 0; i < count; ++i) c += source.sample(pupil, p - taps[i]);
    output.write(c / float(count), pixel);
}
