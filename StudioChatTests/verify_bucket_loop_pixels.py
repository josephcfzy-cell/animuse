import concurrent.futures, pathlib, subprocess, sys
from PIL import Image
directory=pathlib.Path(sys.argv[1])
paint=(217,82,36,255)
transparent=(0,0,0,0)
def check(f):
    source=directory/f"F{f}.svg"
    target=source.with_suffix(".png")
    subprocess.run(["inkscape",str(source),"--export-type=png","--export-filename="+str(target)],check=True,capture_output=True)
    im=Image.open(target).convert("RGBA")
    assert im.size==(160,132),(f,im.size)
    active=not 24<=f<36
    verdict=paint if active else transparent
    count=0
    for x in range(37,112,3):
        for y in range(39,97,3):
            q=im.getpixel((x,y))
            assert (q==verdict if active else q[3]==0),(f,x,y,q,verdict)
            count+=1
    mid=78 if 12<=f<36 else 74
    if active:
        for x,y in [(mid,12),(mid,105)]:
            assert im.getpixel((x,y))==paint,(f,x,y,im.getpixel((x,y)))
            count+=1
    for x,y in [(3,55),(150,50),(mid,126)]:
        assert im.getpixel((x,y))[3]==0,(f,x,y)
        count+=1
    return count
with concurrent.futures.ThreadPoolExecutor(max_workers=4) as workers:
    print("PASS welded ring:",sum(workers.map(check,range(48))),"decoded RGBA probes, 48 Animuse SVGs")
