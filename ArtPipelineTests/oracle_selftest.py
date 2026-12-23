"""Show that an exact independent control passes and a localized no-op fails."""
from pathlib import Path
from tempfile import TemporaryDirectory
from xml.etree import ElementTree as ET
import fixture, pixels

def selftest():
    with TemporaryDirectory(prefix="art-oracle-") as p:
        root=Path(p); source=root/"control.svg"
        fixture.write(source)
        for target in ("reopened.svg","restored.svg"): (root/target).write_bytes(source.read_bytes())
        ref=ET.fromstring(source.read_bytes())
        next(e for e in ref.iter() if e.get("id")=="detail").set("opacity","0")
        ET.ElementTree(ref).write(root/"hidden.svg",encoding="utf-8")
        pixels.compare(source,root,320,240,"detail")
        (root/"hidden.svg").write_bytes(source.read_bytes())
        try: pixels.compare(source,root,320,240,"detail")
        except AssertionError as e:
            if str(e)!="native edit invisible": raise
            print("PASS negative control: rendering the unchanged source instead of the edit is detected")
        else: raise AssertionError("an invisible edit passed")

if __name__=="__main__":selftest()
