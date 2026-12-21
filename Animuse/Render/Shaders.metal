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
};

struct BlendUniforms {
    int mode;
    int count;
};

struct StencilUniforms {
    float4x4 matrix;     // target world → matte local
    float4 rect;         // untransformed texture bounds
    float4 settings;     // operation, inverted, weight, posed opacity
    float4 pixelAxes;    // project-pixel X and Y steps in render-target pixels (zero = unexpanded)
    float4 screenSample; // x: screen-space group, y: finite PNG, transparent off-plate
};

static inline float4x4 skinMatrix(constant float4x4* bones, float4 idx, float4 w) {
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

/// W3C Compositing and Blending level 1, separable and non-separable modes.
/// B() takes *straight* colors. Premultiply exactly once, and only over the
/// shared coverage. Otherwise a transparent sprite erases its backdrop.
static inline float matteLum(float3 c) { return 0.30f*c.x + 0.59f*c.y + 0.11f*c.z; }
static inline float matteMin(float3 c) { return min(c.x, min(c.y,c.z)); }
static inline float matteMax(float3 c) { return max(c.x, max(c.y,c.z)); }
static inline float matteSat(float3 c) { return matteMax(c) - matteMin(c); }
static inline float3 matteSetSat(float3 c, float v) {
    float span = matteSat(c);
    return span > 0.0f ? (c - matteMin(c)) * (v / span) : float3(0.0f);
}
static inline float3 matteSetLum(float3 c, float v) {
    c = c + (v - matteLum(c));
    float low = matteMin(c), high = matteMax(c);
    if (low < 0.0f) c = v + (c - v) * (v / (v - low));
    if (high > 1.0f) c = v + (c - v) * ((1.0f - v) / (high - v));
    return c;
}
static inline float matteHard(float b, float s) {
    return s <= 0.5f ? 2.0f*b*s : 1.0f - 2.0f*(1.0f-b)*(1.0f-s);
}
static inline float matteChannel(float b, float s, int mode) {
    switch (mode) {
        case 6: return matteHard(s,b);
        case 7: return matteHard(b,s);
        case 8: {
            if (s <= 0.5f) return b - (1.0f - 2.0f*s)*b*(1.0f-b);
            float d = b <= 0.25f ? ((16.0f*b-12.0f)*b+4.0f)*b : sqrt(b);
            return b + (2.0f*s - 1.0f)*(d - b);
        }
        case 9: return b <= 0.0f ? 0.0f : (s >= 1.0f ? 1.0f : min(1.0f,b/(1.0f-s)));
        case 10: return b >= 1.0f ? 1.0f : (s <= 0.0f ? 0.0f : 1.0f - min(1.0f,(1.0f-b)/s));
        case 11: return abs(b-s);
        case 12: return b + s - 2.0f*b*s;
        default: return s;
    }
}
static inline float3 matteBlend(float3 b, float3 s, int mode) {
    switch (mode) {
        case 13: return matteSetLum(matteSetSat(s,matteSat(b)),matteLum(b));
        case 14: return matteSetLum(matteSetSat(b,matteSat(s)),matteLum(b));
        case 15: return matteSetLum(s,matteLum(b));
        case 16: return matteSetLum(b,matteLum(s));
        default: return float3(matteChannel(b.x,s.x,mode),matteChannel(b.y,s.y,mode),matteChannel(b.z,s.z,mode));
    }
}

static inline float stencilAlpha(float2 point, constant StencilUniforms& m, texture2d<float> image, sampler smp) {
    // Group composites feed clip-space points through their inverse
    // homography. For ordinary sprites the affine transform preserves w=1.
    float4 q = m.matrix * float4(point,0.0f,1.0f);
    // For inverse projection q.w is reciprocal eye depth. Reject
    // back-facing rays and depths closer than PlaneHomography.near=0.01.
    float2 local = (q.w>1e-12f && q.w<=100.0f) ? q.xy/q.w : float2(-1e20f);
    float2 uv = (local - m.rect.xy) / m.rect.zw;
    if (m.screenSample.y > 0.5f) {
        // A bilinear footprint crossing a rotated plate border has only
        // partial coverage. Undo clamp-to-edge's replicated texel weight
        // independently on each axis, including the outer half texel.
        float2 size = float2(image.get_width(),image.get_height());
        float2 valid = saturate(min(uv,1.0f-uv) * size + 0.5f);
        return image.sample(smp,saturate(uv)).a * valid.x * valid.y * m.settings.w;
    }
    if (all(uv >= 0.0f) && all(uv <= 1.0f)) return image.sample(smp,uv).a * m.settings.w;
    return 0.0f;
}

static inline float applyStencil(float accumulated, thread float& prior, float2 world, float2 pixel,
                                 constant StencilUniforms& m, texture2d<float> image, sampler smp) {
    float a = 0.0f;
    if (any(m.pixelAxes != float4(0.0f))) {
        // Dilation of each source alpha precedes inversion, weight and stack
        // compositing. Never stamp a semi-transparent source nine times.
        for (int y = -1; y <= 1; ++y) {
            for (int x = -1; x <= 1; ++x) {
                float2 p = pixel + float(x)*m.pixelAxes.xy + float(y)*m.pixelAxes.zw;
                a = max(a, stencilAlpha(p,m,image,smp));
            }
        }
    } else {
        a = stencilAlpha(m.screenSample.x > 0.5f ? pixel : world,m,image,smp);
    }
    a = (m.settings.y > 0.5f ? 1.0f - a : a) * m.settings.z;
    float op = m.settings.x;
    if (op >= 3.0f) {
        // Independent receiver stack: preserve the inherited coverage
        // until the full local expression, including its unions, is ready.
        prior *= accumulated;
        op -= 3.0f;
        accumulated = op < 0.5f ? 0.0f : 1.0f;
    }
    if (op < 0.5f) return accumulated + (1.0f - accumulated)*a;
    if (op < 1.5f) return accumulated*(1.0f - a);
    return accumulated*a;
}

// Blend modes read the destination through programmable blending (Apple GPUs keep the tile in memory):
// the current colour attachment is passed in as float4 with the [[color(0)]] attribute.
fragment float4 fragment_blend(VertexOut in [[stage_in]],
                               texture2d<float> tex [[texture(0)]],
                               texture2d<float> mask1 [[texture(1)]],
                               texture2d<float> mask2 [[texture(2)]],
                               texture2d<float> mask3 [[texture(3)]],
                               texture2d<float> mask4 [[texture(4)]],
                               texture2d<float> mask5 [[texture(5)]],
                               texture2d<float> mask6 [[texture(6)]],
                               texture2d<float> mask7 [[texture(7)]],
                               texture2d<float> mask8 [[texture(8)]],
                               sampler smp [[sampler(0)]],
                               constant BlendUniforms& blend [[buffer(0)]],
                               constant StencilUniforms* masks [[buffer(1)]],
                               float4 dstColor [[color(0)]]) {
    float4 c = tex.sample(smp, in.uv);
    float4 src = float4(c.rgb * in.color.rgb, c.a) * in.color.a;
    if (blend.count > 0) {
        // Statically bound texture slots avoid an argument buffer requirement.
        float prior = 1.0f;
        float coverage = masks[0].settings.x < 0.5f ? 0.0f : 1.0f;
        if (blend.count > 0) coverage = applyStencil(coverage,prior,in.world,in.position.xy,masks[0],mask1,smp);
        if (blend.count > 1) coverage = applyStencil(coverage,prior,in.world,in.position.xy,masks[1],mask2,smp);
        if (blend.count > 2) coverage = applyStencil(coverage,prior,in.world,in.position.xy,masks[2],mask3,smp);
        if (blend.count > 3) coverage = applyStencil(coverage,prior,in.world,in.position.xy,masks[3],mask4,smp);
        if (blend.count > 4) coverage = applyStencil(coverage,prior,in.world,in.position.xy,masks[4],mask5,smp);
        if (blend.count > 5) coverage = applyStencil(coverage,prior,in.world,in.position.xy,masks[5],mask6,smp);
        if (blend.count > 6) coverage = applyStencil(coverage,prior,in.world,in.position.xy,masks[6],mask7,smp);
        if (blend.count > 7) coverage = applyStencil(coverage,prior,in.world,in.position.xy,masks[7],mask8,smp);
        src *= coverage * prior;
    }
    float4 d = dstColor;
    float sa = src.a, da = d.a;
    // The textures are premultiplied. Keep the non-overlapping coverage of both
    // inputs; otherwise transparent texels in a multiply/darken layer erase the backdrop.
    float outA = sa + da * (1.0 - sa);
    float3 outside = src.rgb * (1.0 - da) + d.rgb * (1.0 - sa);
    float3 outRGB;
    switch (blend.mode) {
        case 1: outRGB = outside + src.rgb * d.rgb; break;                        // multiply
        case 2: outRGB = src.rgb + d.rgb - src.rgb * d.rgb; break;                // screen
        case 3: return min(src + d, float4(1.0f)); // CSS plus-lighter, already premultiplied
        case 4: outRGB = outside + min(src.rgb * da, d.rgb * sa); break;          // darken
        case 5: outRGB = outside + max(src.rgb * da, d.rgb * sa); break;          // lighten
        case 0: outRGB = src.rgb + d.rgb * (1.0 - sa); break;
        default: {
            outRGB = outside;
            if (sa > 0.0f && da > 0.0f) {
                float3 b = saturate(d.rgb / da), s = saturate(src.rgb / sa);
                outRGB += matteBlend(b,s,blend.mode) * (sa*da);
            }
            break;
        }
    }
    return float4(min(outRGB, outA), outA);
}

// Multiplane: the isolated, premultiplied colour plane is blurred by MPS. Read
// pixel centres from its overscan area one-to-one; do not multiply alpha again.
struct DepthVertex {
    float4 position [[position]];
};

vertex DepthVertex vertex_depth_plane(uint id [[vertex_id]]) {
    DepthVertex out;
    out.position = float4(id == 1 ? 3.0 : -1.0, id == 2 ? 3.0 : -1.0, 0.0, 1.0);
    return out;
}

fragment float4 fragment_depth_plane(DepthVertex in [[stage_in]],
                                     texture2d<float, access::read> image [[texture(0)]],
                                     constant uint& margin [[buffer(0)]]) {
    return image.read(uint2(in.position.xy) + uint2(margin));
}
