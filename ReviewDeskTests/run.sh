#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
scratch=$(mktemp -d "${TMPDIR:-/tmp}/animuse-review.XXXXXX")
trap 'rm -rf -- "$scratch"' EXIT
sw="${SWIFTC:-swiftc}"
"$sw" -frontend -parse -target arm64-apple-ios17.0 \
  Animuse/{UI/{DocumentSheet,ReviewDeskSheet},Core/ReviewDraftNote,IO/ReviewReceipt}.swift NativeTests/ReviewDeskAcceptanceTests.swift
"$sw" -parse-as-library -swift-version 5 -module-cache-path "$scratch/modules" -j "${SWIFT_JOBS:-2}" \
  Animuse/Core/{Geometry,Keyframes,Scene,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Editing,Pose,IK,TimelineEditing,CelExposure,ZipWriter,ZipReader,PropFactory,HTMExport,LinkedScenes,AnimatedLayerIndex,PortableMedia,AutoRigger,ReviewDraftNote}.swift \
  Animuse/IO/{DocumentLibrary,PortableMediaFiles,ReviewReceipt}.swift ReviewDeskTests/Checks.swift -o "$scratch/check"
mkdir -p "$scratch/proof"
"$scratch/check" create "$scratch/proof"
ffmpeg -v error -f lavfi -i testsrc2=size=640x360:rate=24:duration=2 -c:v libx264 -threads 1 -pix_fmt yuv420p -an "$scratch/proof/fixture.mp4"
python3 -B ReviewDeskTests/exercise.py "$scratch/proof"
"$scratch/check" verify "$scratch/proof"
for pass in 1 2 3; do "$scratch/check" maps "$scratch/proof"; done
if [[ -n "${REVIEW_PROOF:-}" ]]; then
  mkdir -p "$REVIEW_PROOF"
  cp "$scratch/proof"/{cut1.animuse,cut2.animuse,annotated.animuse,restored.animuse,review1.json,review2.json,review3.json,fixture.mp4,rational.animuse,rational.json,nested.json,nested.animuse,nested-reordered.animuse} "$REVIEW_PROOF/"
  if [[ -f "$scratch/proof/screen.png" ]]; then cp "$scratch/proof/screen.png" "$REVIEW_PROOF/"; fi
fi
