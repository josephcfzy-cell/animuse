#!/usr/bin/env bash
# Core/editor/AI contract checks. Does not request network, audio recording, or App Store permissions.
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
export SWIFTC=${SWIFTC:-swiftc} SWIFT_JOBS=${SWIFT_JOBS:-3}
for test in Tests/run-core-tests.sh FilmPlannerTests/run.sh FilmPreviewTests/run.sh \
    FilmAudioTests/run-film-audio-tests.sh MiMoIntegrationTests/run.sh MiMoWireTests/run.sh \
    MiMoSettingsTests/run.sh PSDVisibilityTests/run.sh HTMExportPrecisionTests/run.sh \
    StudioRigTests/run.sh FilmActingTests/run.sh TimelineEditingTests/run.sh StudioChatTests/run.sh; do
    printf '\n== %s ==\n' "$test"
    bash "$test"
done
