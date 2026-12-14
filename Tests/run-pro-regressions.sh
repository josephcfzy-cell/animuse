#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
export SWIFTC=${SWIFTC:-swiftc} SWIFT_JOBS=${SWIFT_JOBS:-3}
for suite in CelExposureTests PointAnimationTests ActionReferenceTests PortableActionTests LayerCompTests AudioMixerTests GLBTests StudioChatTests; do
    printf '\n== %s ==\n' "$suite"
    bash "$suite/run.sh"
done
if [ "${RUN_PARITY_BASELINE:-0}" = "1" ]; then
    bash Tests/run-parity-regressions.sh
fi
