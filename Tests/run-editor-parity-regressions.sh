#!/usr/bin/env bash
# Host-level verification. Device cameras, Metal and real model API calls
# remain independent gates, not hosts of these tests.
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
export SWIFTC=${SWIFTC:-swiftc} SWIFT_JOBS=${SWIFT_JOBS:-3}
python3 docs/check-parity-matrix.py
for suite in LayerBatchTests InkStrokeTests MeshStageTests FrameDeliveryTests RigGraphTests LiveCastTests StudioChatTests; do
    printf '\n== %s ==\n' "$suite"
    bash "$suite/run.sh"
done
python3 AppleAcceptance/run.py --extended --list
