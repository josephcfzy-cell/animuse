"""Check the CPU/Metal boundary statically. NativeTests runs actual GPU samples on Apple."""
from pathlib import Path
import re

renderer = Path("Animuse/Render/Renderer.swift").read_text()
shader = Path("Animuse/Render/Shaders.metal").read_text()

def body(source):
    return re.search(r"struct StencilUniforms\s*\{([^}]*)\}",source).group(1)

fields = re.findall(r"\bvar (\w+):\s*(\w+(?:<Float>)?)",body(renderer))
types = {"simd_float4x4": "float4x4", "SIMD4<Float>": "float4"}
expected = [(types[kind],name) for name,kind in fields]
actual = re.findall(r"\b(\w+)\s+(\w+);",body(shader))
assert expected == actual == [("float4x4","matrix"),("float4","rect"),("float4","settings"),
                              ("float4","pixelAxes"),("float4","screenSample")]
stride = sum(64 if t=="float4x4" else 16 for t,_ in expected)
assert stride == 128 and stride * 8 <= 4096
assert "length:buffer.count * MemoryLayout<StencilUniforms>.stride" in renderer
assert "var axes = SIMD4<Float>.zero" in renderer and "pixelAxes:axes" in renderer
assert "inverse = inverse * simd_inverse(projection) * ndc.simd4" in renderer
assert "var screenSample: SIMD4<Float> = .zero" in body(renderer)
assert "pixelAxes:axes,screenSample:SIMD4(1,0,0,0)" in renderer
assert "max(a, stencilAlpha(p,m,image,smp))" in shader
assert "stencilAlpha(m.screenSample.x > 0.5f ? pixel : world,m,image,smp)" in shader
assert "constant StencilUniforms* masks [[buffer(1)]]" in shader
for i in range(8):
    call = f"applyStencil(coverage,prior,in.world,in.position.xy,masks[{i}],mask{i+1},smp)"
    assert shader.count(call) == 1, call
    assert f"mask{i+1} [[texture({i+1})]]" in shader
print("PASS Swift/Metal stencil fields, 128-byte stride, world/screen/expanded dispatch, 8 texture slots (static only)")
