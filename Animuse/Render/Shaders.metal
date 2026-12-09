#include <metal_stdlib>
using namespace metal;

struct VertexIn {
    float2 position    [[attribute(0)]];
    float2 uv          [[attribute(1)]];
    float4 color       [[attribute(2)]];
    float4 boneIndex   [[attribute(3)]];
    float4 boneWeight  [[attribute(4)]];
};

struct VertexOut {
    float4 position [[position]];
    float2 uv;
    float4 color;
    float2 world;
};

struct LayerUniforms {
    float4x4 layerMatrix;
    float4 tint;            // rgb tint (onion skin), a = opacity
    float4 maskRect;        // x, y, w, h of the mask layer's mesh bounds in world space; w = 0 → no mask
    float4x4 maskMatrix;    // world → mask layer local space (identity when the mask is not animated)
};

struct BlendUniforms {
    int mode;               // 0 normal, 1 multiply, 2 screen, 3 add, 4 darken, 5 lighten
};

static inline float4x4 skinMatrix(const device float4x4* bones, float4 idx, float4 w) {
    float4x4 m = bones[int(idx.x)] * w.x;
    if (w.y > 0.0) { m = m + bones[int(idx.y)] * w.y; }
    if (w.z > 0.0) { m = m + bones[int(idx.z)] * w.z; }
    if (w.w > 0.0) { m = m + bones[int(idx.w)] * w.w; }
    return m;
}

vertex VertexOut vertex_skinned(uint vid [[vertex_id]],
                                const device VertexIn* vertices [[buffer(0)]],
                                constant float4x4& projection [[buffer(1)]],
                                constant float4x4* bones [[buffer(2)]],
                                constant LayerUniforms& layer [[buffer(3)]]) {
    VertexIn v = vertices[vid];
    float4x4 skin = float4x4(1.0);
    float total = v.boneWeight.x + v.boneWeight.y + v.boneWeight.z + v.boneWeight.w;
    if (total > 0.001) {
        skin = skinMatrix(bones, v.boneIndex, v.boneWeight) * (1.0 / total);
    }
    float4 p = skin * float4(v.position, 0.0, 1.0);
    float4 w = layer.layerMatrix * p;
    p = projection * w;
    VertexOut out;
    out.position = p;
    out.uv = v.uv;
    out.color = v.color * layer.tint;
    out.world = w.xy;
    return out;
}

fragment float4 fragment_textured(VertexOut in [[stage_in]],
                                  texture2d<float> tex [[texture(0)]],
                                  sampler smp [[sampler(0)]]) {
    float4 c = tex.sample(smp, in.uv);
    // Texture and output are premultiplied alpha; tint.rgb tints (onion skin), tint.a is opacity.
    return float4(c.rgb * in.color.rgb, c.a) * in.color.a;
}

// Blend modes read the destination through programmable blending (Apple GPUs keep the tile in memory).
struct PixelOut {
    float4 color [[color(0)]];
};

fragment PixelOut fragment_blend(VertexOut in [[stage_in]],
                                 texture2d<float> tex [[texture(0)]],
                                 texture2d<float> mask [[texture(1)]],
                                 sampler smp [[sampler(0)]],
                                 constant BlendUniforms& blend [[buffer(0)]],
                                 constant LayerUniforms& layer [[buffer(1)]],
                                 PixelOut dst [[color(0)]]) {
    float4 c = tex.sample(smp, in.uv);
    float4 src = float4(c.rgb * in.color.rgb, c.a) * in.color.a;
    if (layer.maskRect.w > 0.0) {
        float2 mp = (layer.maskMatrix * float4(in.world, 0.0, 1.0)).xy;
        float2 muv = (mp - layer.maskRect.xy) / layer.maskRect.zw;
        if (any(muv < 0.0) || any(muv > 1.0)) { src = 0.0; }
        else { float ma = mask.sample(smp, muv).a; src *= ma; }
    }
    float4 d = dst.color;
    float sa = src.a, da = d.a;
    float3 outRGB;
    switch (blend.mode) {
        case 1: outRGB = src.rgb * d.rgb; break;                               // multiply (premultiplied)
        case 2: outRGB = src.rgb + d.rgb - src.rgb * d.rgb; break;             // screen
        case 3: outRGB = src.rgb + d.rgb; break;                               // add
        case 4: outRGB = min(src.rgb, d.rgb); break;                           // darken
        case 5: outRGB = max(src.rgb, d.rgb); break;                           // lighten
        default: outRGB = src.rgb + d.rgb * (1.0 - sa); break;
    }
    float outA = (blend.mode == 0) ? (sa + da * (1.0 - sa)) : max(sa, da);
    PixelOut o;
    o.color = float4(min(outRGB, outA), outA);
    return o;
}
