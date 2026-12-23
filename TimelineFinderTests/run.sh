#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
t=$(mktemp -d "/tmp/animuse-finder.XXXXXX")
trap 'rm -rf -- "$t"' EXIT
out="${ANIMUSE_FINDER_OUTPUT:-$t}"
mkdir -p "$out"
"${SWIFTC:-swiftc}" -frontend -parse -target arm64-apple-ios17.0 \
 Animuse/{App/AppModel,App/AppModel+StudioHandoff,AI/StudioDesk,AI/StudioViewport,Core/TimelineFinder,UI/TimelinePanel}.swift UITests/TimelineFinderUITests.swift
# Compile the exact production viewport parser. Only its shape factory, regex
# and schema declarations are extracted; full controllers run in StudioChatTests.
{
  sed '/^\/\/\/ The legacy decoder/,$d' Animuse/AI/Planner.swift
  echo 'extension ActionSpec {'
  sed -n '/^    enum CodingKeys: String, CodingKey {$/,/^    }/p' Animuse/AI/Planner.swift
  echo '}'
  sed -n '/^enum StudioPhrases {/,/^    }/p' Animuse/AI/StudioPhrases.swift
  echo '}'
  echo 'enum StudioDesk {'
  sed -n '/^    static let id = /p; /^    static func action(/,/^    }/p' Animuse/AI/StudioDesk.swift
  echo '}'
} > "$t/Schema.swift"
"${SWIFTC:-swiftc}" -swift-version 5 -module-cache-path "$t/modules" -j "${SWIFT_JOBS:-2}" \
 Animuse/Core/{Geometry,Keyframes,Scene,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Editing,Pose,IK,TimelineEditing,CelExposure,ZipWriter,ZipReader}.swift \
 Animuse/Core/{PlaybackClock,PropFactory,HTMExport,AnimatedLayerIndex,LayerSequencer,TimelineRipple,StageLanes,TimelineFinder,LinkedScenes}.swift \
 Animuse/Audio/{VoiceSamples,AudioMixEngine}.swift Animuse/Export/PSDLayerVisibility.swift Animuse/AI/StudioViewport.swift "$t/Schema.swift" TimelineFinderTests/main.swift -o "$t/check"
"$t/check" "$out"
python3 -B TimelineFinderTests/verify.py "$out"
