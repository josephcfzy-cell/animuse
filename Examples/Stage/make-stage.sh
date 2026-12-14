#!/usr/bin/env bash
set -euo pipefail
here=$(cd -- "$(dirname -- "$0")" && pwd)
root=$(cd -- "$here/../.." && pwd)
output=${1:-"$here/Generated"}
mkdir -p -- "$output"
output=$(cd -- "$output" && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/animuse-stage.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
export PYTHONDONTWRITEBYTECODE=1
# Optional second argument: local source root of an older release. Only the
# Swift app's source files are read from it. Use trusted checkouts exclusively.
cd -- "${2:-$root}"
sources=()
while IFS= read -r -d '' file; do sources+=("$file"); done < <(
    find Animuse/Core Animuse/Character Animuse/AI -name '*.swift' ! -name 'FoundationModelsPlanner.swift' -type f -print0
)
"${SWIFTC:-swiftc}" -swift-version 5 -module-cache-path "$work/modules" -Onone \
  -j "${SWIFT_JOBS:-3}" -o "$work/stage" "${sources[@]}" \
  Animuse/Audio/{ShortFilmAudio,ShortFilmScore,VoiceSamples}.swift "$here/main.swift"
"$work/stage" "$here/LastLight.storyboard.json" "$output"
if [[ ${RENDER_MOVIE:-1} == 1 ]]; then
  python3 "$here/lastlight.py" "$output" --jobs "${RENDER_JOBS:-3}"
fi
