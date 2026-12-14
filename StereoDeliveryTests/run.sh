#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
scratch=$(mktemp -d "${TMPDIR:-/tmp}/animuse-stereo-check.XXXXXXXX")
trap 'rm -rf -- "$scratch"' EXIT
export TMPDIR="$scratch" XDG_CACHE_HOME="$scratch/cache"
export SWIFTC="${SWIFTC:-swiftc}" SWIFT_JOBS="${SWIFT_JOBS:-3}"
proof="${STEREO_PROOF:-$scratch/proof}"
mkdir -p -- "$proof" "$XDG_CACHE_HOME"
if [[ -n "$(ls -A "$proof")" ]]; then echo "Use an empty STEREO_PROOF." >&2; exit 2; fi
"$SWIFTC" -frontend -parse -target arm64-apple-ios17.0 \
    Animuse/UI/{StereoDeliverySheet,ExportPanel}.swift Animuse/App/AppModel+StereoDelivery.swift \
    Animuse/Export/{StereoMovie,StereoDelivery}.swift NativeTests/StereoDeliveryAcceptanceTests.swift
STEREO_CHECKS=1 STEREO_OPTIMIZATION=-Onone bash Tools/StereoRender/build.sh "$scratch/check"
"$scratch/check" "$proof"
if [[ "${STEREO_PIXELS:-0}" == 1 ]]; then
    python3 -B StereoDeliveryTests/mesh_pixels.py "$proof"
    python3 -B StereoDeliveryTests/audio.py "$proof"
    STEREO_CHECKS=0 bash Tools/StereoRender/build.sh "$scratch/render"
    python3 -B StereoDeliveryTests/pixels.py "$proof" "$scratch/render"
fi
