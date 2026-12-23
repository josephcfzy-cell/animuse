#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
tmp=$(mktemp -d "${TMPDIR:-/tmp}/playback-appearance.XXXXXX"); trap 'rm -rf -- "$tmp"' EXIT
cp PlaybackAppearanceTests/Checks.swift "$tmp/main.swift"
# The zlib shim module map is for Linux hosts; the Apple SDK already ships one and
# a second definition of module `zlib` fails the CoreFoundation module build.
flags=()
if [[ "$(uname -s)" == Linux ]]; then flags+=(-I SequenceColorTests/zshim); fi
# The real DiagLog persists under the user's document directory, which this host never
# touches; Planner.swift's diagnostics hook only needs the same signatures.
cat > "$tmp/DiagLogStub.swift" <<'SWIFT'
enum DiagLog {
    static func note(_ category:String,_ message:String) {}
    static func error(_ category:String,_ message:String) {}
    static func step(_ category:String,_ message:String) {}
    static func redacted(_ text:String) -> String { "" }
}
SWIFT
sources=()
# The AI sources reach three Export types (master recovery, batch queue and checkpoints).
while IFS= read -r -d '' f; do sources+=("$f"); done < <(find Animuse/Core Animuse/Character Animuse/AI \
    Animuse/Export/FilmMasterMedia.swift Animuse/Export/BatchRenderQueue.swift Animuse/Export/BatchCheckpoint.swift \
    -type f -name '*.swift' ! -name 'DiagLog.swift' ! -name 'FoundationModelsPlanner.swift' -print0)
"${SWIFTC:-swiftc}" -swift-version 5 ${flags[@]+"${flags[@]}"} -module-cache-path "$tmp/modules" -j "${SWIFT_JOBS:-3}" \
    "${sources[@]}" "$tmp/DiagLogStub.swift" "$tmp/main.swift" PlaybackAppearanceTests/MirrorFixture.swift NativeTests/MannequinFixture.swift -o "$tmp/check"
out="${PLAYBACK_OUTPUT:-$tmp}"; mkdir -p "$out"; "$tmp/check" "$out"
if [[ ${PLAYBACK_PIXELS:-0} == 1 ]]; then python3 PlaybackAppearanceTests/pixels.py "$out"; fi
