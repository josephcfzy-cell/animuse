#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
scratch="$(mktemp -d "${TMPDIR:-/tmp}/animuse-reel-test.XXXXXXXX")"
trap 'rm -rf -- "$scratch"' EXIT
if [[ -n "${REEL_BIN:-}" ]]; then
    tool="$REEL_BIN"
else
    tool="$scratch/animuse-reel"
    bash Tools/ReelRender/build.sh "$tool"
fi
python3 ReelRenderTests/verify.py "$tool" "$scratch/case"
if (( $# == 2 )); then
    "$tool" --output "$scratch/observatory" "$1" "$2"
    python3 ReelRenderTests/verify.py --observatory "$scratch/observatory" "$1" "$2"
elif (( $# != 0 )); then
    echo "optional: pass Shot-A.animuse-pack Shot-B.animuse-pack from Examples/Parity" >&2
    exit 2
fi
