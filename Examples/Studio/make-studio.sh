#!/usr/bin/env bash
set -euo pipefail
here=$(cd -- "$(dirname -- "$0")" && pwd)
root=$(cd -- "$here/../.." && pwd)
output=${1:-"$here/Generated"}
mkdir -p -- "$output"
output=$(cd -- "$output" && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/animuse-studio.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
export PYTHONDONTWRITEBYTECODE=1
cd -- "$root"
sources=()
while IFS= read -r -d '' file; do sources+=("$file"); done < <(
    find Animuse/Core Animuse/Character Animuse/AI -name '*.swift' ! -name 'FoundationModelsPlanner.swift' -type f -print0
)
"${SWIFTC:-swiftc}" -swift-version 5 -module-cache-path "$work/modules" -Onone \
  -j "${SWIFT_JOBS:-3}" -o "$work/studio" "${sources[@]}" \
  Animuse/Audio/{ShortFilmAudio,ShortFilmScore,VoiceSamples}.swift "$here/main.swift"
"$work/studio" "$here/Harbor.storyboard.json" "$output"
if [[ ${RENDER_MOVIE:-1} == 1 ]]; then
  python3 "$here/harbor.py" "$output" --jobs "${RENDER_JOBS:-3}"
fi
