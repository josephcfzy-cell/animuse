#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
tmp=$(mktemp -d "${TMPDIR:-/tmp}/animuse-moviebatch.XXXXXXXX")
trap 'rm -rf -- "$tmp"' EXIT
export XDG_CACHE_HOME="$tmp/cache"
export OPENBLAS_NUM_THREADS=1
out="${ANIMUSE_MOVIE_EVIDENCE:-$tmp/proof}"
FRAME_OPTIMIZATION="${FRAME_OPTIMIZATION:--Onone}" bash Tools/FrameRender/build.sh "$tmp/render"
args=()
if [[ -n "${ANIMUSE_RENDER_CHAT:-}" ]]; then args+=("$ANIMUSE_RENDER_CHAT"); fi
python3 -B MovieBatchTests/verify.py "$tmp/render" FrameBatchTests/Transfer.animuse "$out" ${args[@]+"${args[@]}"}
bash MovieBatchTests/controller.sh "$out/Clock-30000-1001.animuse-pack" "$out/Controller"
