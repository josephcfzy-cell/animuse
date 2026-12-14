#!/usr/bin/env python3
"""Render Last Light via the same trusted SVG player as Examples/Cinema."""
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
    html = args.directory / 'LastLight.preview.html'
    page, svg, data = render.extract(html)
    render.movie(html, svg, page, data, args.directory / 'LastLight.mp4', args.jobs,
                 seconds=14, cuts=(0, 5, 8, 12), stem='LastLight', title='钟楼还亮着 · Last Light')


if __name__ == '__main__':
    main()
