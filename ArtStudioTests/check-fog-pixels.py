"""CPU portability check on the actual Swift-exported gradient fixture (not iOS Metal)."""
from pathlib import Path
import sys
import xml.etree.ElementTree as ET
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"ArtPipelineTests"))
from pixels import pixels
if len(sys.argv)!=2: raise SystemExit("expected the native test's ANIMUSE_ALPHA_TEST_SVG file")
out=pixels(ET.parse(sys.argv[1]).getroot(),256,256)
alpha=[int(out[128,x,3]) for x in (12,128,242)]
assert alpha[0]<17 and 48<=alpha[1]<=80 and 105<=alpha[2]<=139,alpha
print("PASS CPU native-export fog gradient: alpha x=12,128,242 ->",alpha,"(transparent leading stop, per-mark opacity 0.5).")
