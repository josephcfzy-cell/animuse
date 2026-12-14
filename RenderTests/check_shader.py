from pathlib import Path
import ast,operator,itertools,re,math
shader = Path("Animuse/Render/Shaders.metal").read_text()
def parse(expr):
    return ast.parse(expr.replace("src.rgb","sc").replace("d.rgb","dc"),mode="eval").body
def run(e,inputs):
    if isinstance(e,ast.Name): return inputs[e.id]
    if isinstance(e,ast.Constant): return float(e.value)
    if isinstance(e,ast.BinOp):
        return {ast.Add:operator.add,ast.Sub:operator.sub,ast.Mult:operator.mul}[type(e.op)](run(e.left,inputs),run(e.right,inputs))
    if isinstance(e,ast.Call): return {'min':min, 'max':max}[e.func.id](*(run(a,inputs) for a in e.args))
    raise TypeError(e)
alpha=parse(re.search(r'float outA = (.*?);',shader).group(1))
outside=parse(re.search(r'float3 outside = (.*?);',shader).group(1))
terms={int(mode or 0):parse(expr) for mode,expr in re.findall(r'(?:case (\d+)|default): outRGB = (.*?);',shader)}
# plus-lighter returns a premultiplied float4 directly: the saturation
# applies to the alpha channel too, unlike straight-colour source-over.
# Parse the actual return expression instead of replacing it with a proxy
# outRGB expression or silently skipping this mode.
plus_expr = re.search(r"case 3:\s*return (.*?);",shader).group(1)
plus = parse(re.sub(r"float4\(([0-9]+(?:\.[0-9]+)?)f?\)",r"\1",plus_expr))
assert set(terms)=={0,1,2,4,5}
count=0
for s,d,sa,da in itertools.product([0,.25,.5,.75,1],repeat=4):
    inputs=dict(sc=s*sa,dc=d*da,sa=sa,da=da)
    inputs['outside']=run(outside,inputs)
    a=run(alpha,inputs)
    assert math.isclose(a,1-(1-sa)*(1-da),abs_tol=1e-6)
    for i,blend in enumerate([s,s*d,1-(1-s)*(1-d),min(1,s+d),min(s,d),max(s,d)]):
        if i == 3:
            opacity=run(plus,dict(src=sa,d=da))
            assert math.isclose(opacity,min(1,sa+da),abs_tol=1e-6)
            ref=min(1,s*sa+d*da)
            result=run(plus,dict(src=s*sa,d=d*da))
        else:
            opacity=a
            ref=(1-da)*sa*s+(1-sa)*da*d+sa*da*blend
            result=run(terms[i],inputs)
        assert math.isclose(result,ref,abs_tol=1e-6) and 0<=result<=opacity
        count+=1
print('PASS',count,'scalar blend cases (formula check; not Metal execution)')
