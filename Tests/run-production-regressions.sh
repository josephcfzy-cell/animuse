#!/usr/bin/env bash
# Local checks of the native data models, real editor transactions and
# supported portable render/decode paths. Does not certify Apple runtime.
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
export SWIFTC=${SWIFTC:-swiftc} SWIFT_JOBS=${SWIFT_JOBS:-3}
python3 docs/check-parity-matrix.py
for suite in TimelineEditingTests PortableActionTests CelExposureTests LiquidShapeTests MotionTrackingTests SequenceColorTests StudioChatTests; do
    printf '\n== %s ==\n' "$suite"
    bash "$suite/run.sh"
done
if [ "${RUN_PRO_BASELINE:-0}" = "1" ]; then bash Tests/run-pro-regressions.sh; fi
