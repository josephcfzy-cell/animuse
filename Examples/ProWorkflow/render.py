#!/usr/bin/env python3
"""Render only the bundled, strongly checked WindBench production fixture."""
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'Cinema'))
import render
d=Path(sys.argv[1])
h=d/'WindBench.preview.html'
page,svg,data=render.extract(h)
render.movie(h,svg,page,data,d/'WindBench.mp4',4,seconds=4,cuts=(0,),stem='WindBench',title='风标工作台 · 可编辑制作验收',dimensions=(960,540))
render.board(h,svg,data,d/'WindBench-board.jpg',3,[0,20,48,72,95])
