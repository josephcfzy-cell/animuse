#!/usr/bin/env bash
# Run the real Swift synthesis codec and film creation side by side with a
# captured-in-process HTTP exchange. No DNS, keys, or Xiaomi quota required.
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
# Fail closed if the compile-time mock URL protocol hook changes.
grep -qF 'configuration.protocolClasses = [MiMoOfflineProtocol.self]' Animuse/Audio/MiMoTTS.swift || {
  echo "Missing offline URL protocol; refusing to run." >&2
  exit 2
}
scratch=$(mktemp -d "${TMPDIR:-/tmp}/animuse-mimo-film.XXXXXX")
trap 'rm -rf -- "$scratch"' EXIT
export TMPDIR="$scratch"
export CLANG_MODULE_CACHE_PATH="$scratch/clang"
python3 - "$scratch/line1.wav" "$scratch/line2.wav" <<'FIXTURES'
import math, struct, sys, wave
# Two independently encoded PCM16 cues distinguish swapped/replayed lines.
for path, frequency, frames in [(sys.argv[1], 440, 12000), (sys.argv[2], 660, 6000)]:
    with wave.open(path, "wb") as dest:
        dest.setparams((1, 2, 24000, 0, "NONE", "not compressed"))
        dest.writeframes(b"".join(struct.pack("<h", round(13500*math.sin(2*math.pi*frequency*i/24000))) for i in range(frames)))
FIXTURES
sources=()
while IFS= read -r -d '' path; do sources+=("$path"); done < <(
  find Animuse/Core Animuse/Character Animuse/AI -name '*.swift' ! -name FoundationModelsPlanner.swift -print0
)
"${SWIFTC:-swiftc}" -D MIMO_WIRE_TESTS -parse-as-library -swift-version 5 -module-cache-path "$scratch/modules" \
    -j "${SWIFT_JOBS:-4}" -o "$scratch/run" "${sources[@]}" \
    Animuse/Audio/{VoiceSamples,AudioEnvelope,ShortFilmAudio,ShortFilmScore,MiMoTTS}.swift \
    Animuse/App/AppModel+{FilmWorkflow,MiMoNarration}.swift MiMoIntegrationTests/main.swift
"$scratch/run" "$scratch/line1.wav" "$scratch/line2.wav" Examples/Cinema/Homeward.storyboard.json
