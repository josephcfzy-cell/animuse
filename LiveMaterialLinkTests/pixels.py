"""Independent CPU witness for real native contour/eye/transform edits. No art generation."""
import sys
from pathlib import Path
import numpy as np
from xml.etree import ElementTree as ET
root,out=map(Path,sys.argv[1:3]);sys.path.insert(0,str(root/'ArtPipelineTests'))
from pixels import pixels
def read(n):return pixels(ET.parse(out/(n+'.svg')).getroot(),360,230)
rest,old,edit,off,paintoff,moved,parented,deleted=map(read,('rest','snapshot','edited','eye-off','paint-off','translated','nested-move','source-deleted'))
d=lambda a,b:np.abs(a.astype(np.int16)-b.astype(np.int16)).max(axis=2)
assert np.array_equal(read('key0'),rest) and np.array_equal(read('key1'),edit),'keyed contour geometry not followed'
assert np.array_equal(read('bone0'),rest) and np.array_equal(read('bone1'),moved),'rigid bone moved the owner but not its material'
assert np.array_equal(rest,old),'base live result differs from original vanilla snapshot'
assert d(rest,paintoff).sum()>100000,'fixture did not paint'
assert np.max(edit[48:61,172:190,3])==0 and np.min(rest[48:61,172:190,3])==255,'native point edit not reflected in clipped output'
assert np.array_equal(rest[6:190,137:147],edit[6:190,137:147]),'foreground touched'
# Bright grain translates over the nonmoving surface but remains below foreground.
assert np.array_equal(rest[67:75,83:88],moved[67:75,134:139]) is False,'foreground not occluding translated grain'
assert np.array_equal(rest[64:80,79:83],moved[64:80,130:134]),'grain appears to slide instead of following source translation'
assert np.array_equal(moved[:,:-18],parented[:,18:]),'parent transform duplicated'
assert np.count_nonzero(off[:,:131,3])==0 and np.count_nonzero(deleted[:,:130,3])==0,'hidden/deleted owner leaked unclipped paint'
print('Pixels: rest vs snapshot exact; point edit removed %d pixels with >8 scalar delta; hard foreground unchanged; animated owner+parent moves and off/delete passed.'%np.sum(d(rest,edit)>8))
