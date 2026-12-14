#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
export SWIFTC=${SWIFTC:-swiftc} SWIFT_JOBS=${SWIFT_JOBS:-3}
for feature in RigSetTests LinkedSceneTests MultiplaneTests BatchRenderTests StudioChatTests TraceGuideTests; do
    printf '\n== %s ==\n' "$feature"
    bash "$feature/run.sh"
done
if [ "${RUN_STUDIO_BASELINE:-0}" = "1" ]; then
    bash Tests/run-studio-regressions.sh
fi
