#!/usr/bin/env bash
# Core outputs exercise the production dispatch and PSD encoder. The portable
# display driver is the app's SVG renderer read through Cairo, never a fake pixel.
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/animuse-psd-seq.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
export TMPDIR="$work" XDG_CACHE_HOME="$work/cache"
proof="${PSD_PROOF:-$work/proof}"
mkdir -p "$proof" "$XDG_CACHE_HOME"
if [[ -n "$(ls -A "$proof")" ]]; then echo "Use an empty PSD_PROOF directory." >&2; exit 2; fi
sw="${SWIFTC:-swiftc}"
"$sw" -frontend -parse -target arm64-apple-ios17.0 Animuse/{Render/Renderer,Core/PSDWriter,UI/ExportPanel,UI/StudioHandoffSheet,AI/Planner,AI/StudioSequence,AI/StudioDiscovery,Export/PSDSequence,Export/Exporter,Export/LayerCompArchive,App/AppModel+IO,App/AppModel+StudioHandoff}.swift
# Extract the actual Exporter.export PSD branch. Apple-only legacy, animation
# and movie formats are unreachable here and fail if the dispatch regresses.
{
  echo 'import Foundation'
  awk '/^public struct ActionSpec:/ {on=1} /^\/\/\/ The legacy decoder/ {exit} on {print}' Animuse/AI/Planner.swift
  awk '/^enum ExportFormat:/ {on=1} /^    \/\/\/ Layered PSD of/ {exit} on {print}' Animuse/Export/Exporter.swift
  cat <<'SWIFT'
    func exportAnimated(project: Project, options: ExportOptions,
        progress: @escaping @Sendable (Double) -> Void) throws -> Output { fatalError("animated") }
    func exportPSD(project: Project, depth: Int, time: Double,
        progress: @escaping @Sendable (Double) -> Void) throws -> Output { fatalError("legacy") }
SWIFT
  awk '/^    func export\(project:/ {on=1} /^        guard let renderer else/ && on {exit} on {print}' Animuse/Export/Exporter.swift
  echo '        fatalError("wrong export format")'
  echo '    }'
  echo '}'
  # The sequence dispatch reads frame ranges with the phrase matcher; only
  # that one matcher is compiled here, not the whole command catalogue.
  echo 'enum StudioPhrases {'
  sed -n -E '/^    static func match\(_ pattern: String, _ source: String\) -> \[String\]\? \{/,/^    }/p' Animuse/AI/StudioPhrases.swift
  echo '}'
} > "$work/Dispatch.swift"
flags=(-I Tools/FrameRender/C)
if [[ "$(uname -s)" == Linux ]]; then
    flags+=(-I SequenceColorTests/zshim -Xlinker -l:librsvg-2.so.2 -Xlinker -l:libcairo.so.2 -Xlinker -l:libgobject-2.0.so.0 -Xlinker -lz)
else
    pkg-config --atleast-version=2.46 librsvg-2.0
    read -r -a libs <<< "$(pkg-config --libs-only-L --libs-only-l librsvg-2.0 cairo gobject-2.0)"
    flags+=(${libs[@]+"${libs[@]}"})
fi
"$sw" -swift-version 5 -module-cache-path "$work/modules" -j "${SWIFT_JOBS:-2}" ${flags[@]+"${flags[@]}"} \
    Animuse/Core/{Geometry,Keyframes,Pose,Project,RigSets,Multiplane,FilmExposureRenderer,PathTools,VectorPointAnimation,Scene,IK,PropFactory,HTMExport,LayerComps,ZipWriter,ZipReader,PSD,PSDWriter}.swift \
    Animuse/Export/{LayerCompArchive,FrameBitmap,FrameJPEG,FrameDelivery,StandaloneSVG,PSDSequence,PSDLayerVisibility}.swift \
    Animuse/AI/StudioSequence.swift Tools/FrameRender/SVGHost.swift "$work/Dispatch.swift" PSDSequenceTests/Checks.swift -o "$work/check"
"$work/check" "$proof"
python3 -B PSDSequenceTests/verify.py "$proof"
