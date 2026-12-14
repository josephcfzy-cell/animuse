#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/animuse-svg.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
out=${SVG_PROOF:-"$work/proof"}
mkdir -p "$out"
{
  echo 'import Foundation'
  sed -n '/^public enum TextFactory {/,/^}/p' Animuse/AI/SceneActions.swift
  sed -n '/^enum FrameDeliveryProblem:/,/^}/p' Animuse/Export/FrameDelivery.swift
  # Unmodified production schema, path-free intents, local picker branch and snapshot.
  sed '/^\/\/\/ The legacy decoder/,$d' Animuse/AI/Planner.swift
  echo 'extension ActionSpec {'
  sed -n '/^    enum CodingKeys: String, CodingKey {$/,/^    }/p' Animuse/AI/Planner.swift
  echo '}'
  sed -n '/^enum StudioPhrases {/,/^    }/p' Animuse/AI/StudioPhrases.swift
  echo '}'
  sed -n '/^enum StudioMedia {/,/^}/p' Animuse/AI/StudioMedia.swift
  echo 'extension StudioMedia {'
  sed -n '/^    static func selectedSVG(/,/^    }/p' Animuse/App/AppModel+StudioMedia.swift
  echo '}'
} > "$work/Profile.swift"
"${SWIFTC:-swiftc}" -swift-version 5 -whole-module-optimization -num-threads 1 -module-cache-path "$work/modules" \
  Animuse/Core/{Geometry,Keyframes,Pose,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Scene,IK,PropFactory,HTMExport,LayerComps,ZipWriter,ZipReader,SVGParser,SVGScene,SVGScene+Build}.swift \
  Animuse/AI/StudioMovie.swift Animuse/IO/PortableMediaFiles.swift \
  Animuse/Core/{Editing,TimelineEditing,CelExposure,LinkedScenes,AnimatedLayerIndex,PortableMedia,AutoRigger}.swift \
  Animuse/Export/StandaloneSVG.swift "$work/Profile.swift" SVGImportTests/main.swift -o "$work/check"
"$work/check" "$out"
if [[ "${SVG_PIXELS:-0}" == 1 ]]; then python3 -B SVGImportTests/pixels.py "$out"; fi
