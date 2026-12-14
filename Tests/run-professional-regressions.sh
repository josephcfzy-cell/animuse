#!/usr/bin/env bash
# In-process editor commands, portable render/decode, and verified source exchange.
# Apple device / SwiftUI / provider validation require separate environments.
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
export SWIFTC=${SWIFTC:-swiftc} SWIFT_JOBS=${SWIFT_JOBS:-3}
python3 docs/check-parity-matrix.py
for suite in PointGroupTests SequenceColorTests Camera3DTests LuaTests MohoExchangeTests FacePerformanceTests ChainIKTests StudioRigTests StudioChatTests; do
    printf '\n== %s ==\n' "$suite"
    bash "$suite/run.sh"
done
python3 AppleAcceptance/run.py --list
bash Tests/run-core-tests.sh
