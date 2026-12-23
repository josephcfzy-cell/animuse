"""Parametric stress drawing; not AI artwork or a benchmark of visual taste."""

from pathlib import Path
import sys
from xml.etree import ElementTree as E

def write(path):
    a=E.Element('svg',xmlns='http://www.w3.org/2000/svg',width='320',height='240',viewBox='0 0 320 240',
                attrib={'stroke-linecap':'round','stroke-linejoin':'round'})
    defs=E.SubElement(a,'defs')
    linear=E.SubElement(defs,'linearGradient',id='light',x1='0',y1='0',x2='1',y2='1')
    for at,color in [('0','#844673'),('0.46','#B67968'),('1','#24263C')]: E.SubElement(linear,'stop',{'offset':at,'stop-color':color})
    E.SubElement(a,'rect',width='320',height='240',fill='#EEF1E6')
    for r in range(20):
        row=E.SubElement(a,'g')
        for c in range(27):
            E.SubElement(row,'circle',cx=str(4+c*12),cy=str(4+r*12),r=str(1+(r+c)%3),fill=['#C3CBC9','#D4CAC1'][(r+c)%2])
    # Translated clip; group transform includes rotation and reflection.
    clip=E.SubElement(defs,'clipPath',id='cut')
    E.SubElement(clip,'ellipse',cx='55',cy='31',rx='53',ry='27')
    g=E.SubElement(a,'g',id='detail',transform='translate(195 91) rotate(12) scale(-1 1)')
    g=E.SubElement(g,'g',{'clip-path':'url(#cut)'})
    E.SubElement(g,'path',d='M0 0 H110 V64 H0Z',fill='url(#light)')
    # Obvious stripe tests phase/orientation, not just whether the layer exists.
    E.SubElement(g,'path',{'d':'M0 39 Q45 10 107 30','stroke':'#FFE5AA','fill':'none','stroke-width':'3','stroke-dasharray':'3 5'})
    path.write_bytes(E.tostring(a,encoding='utf-8'))

if __name__=='__main__':write(Path(sys.argv[1]))
