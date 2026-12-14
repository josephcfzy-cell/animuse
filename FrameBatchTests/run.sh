#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
root=$(mktemp -d "${TMPDIR:-/tmp}/animuse-frame-batch.XXXXXXXX")
trap 'rm -rf -- "$root"' EXIT
work="${ANIMUSE_JOB_EVIDENCE:-$root/proof}"
tmp="${TMPDIR:-/tmp}"
TMPDIR="$tmp" FRAME_OPTIMIZATION="${FRAME_OPTIMIZATION:--Onone}" bash Tools/FrameRender/build.sh "$root/animuse-render"
python3 -B FrameBatchTests/verify.py "$root/animuse-render" FrameBatchTests/Transfer.animuse "$work"
