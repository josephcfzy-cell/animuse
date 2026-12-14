#!/usr/bin/env python3
"""Render A Boat Comes Home via the same trusted SVG player as Examples/Cinema."""
import argparse
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'Cinema'))
import render


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('directory', type=Path)
    ap.add_argument('--jobs', type=int, default=3)
    args = ap.parse_args()
    if not 1 <= args.jobs <= 8:
        ap.error('Use between one and eight workers')
    html = args.directory / 'Harbor.preview.html'
    page, svg, data = render.extract(html)
    render.movie(html, svg, page, data, args.directory / 'Harbor.mp4', args.jobs,
                 seconds=20, cuts=(0, 4, 6.5, 9.5, 12.5, 15), stem='Harbor', title='有船回港 · A Boat Comes Home')


if __name__ == '__main__':
    main()
