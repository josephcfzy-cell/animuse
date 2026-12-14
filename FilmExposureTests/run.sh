#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/animuse-exposure.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
proof="${EXPOSURE_PROOF:-$work/proof}"
mkdir -p "$proof"
sw="${SWIFTC:-swiftc}"
cat > "$work/Harness.swift" <<'SWIFT'
import Foundation
final class AppModel {
    var project = Project()
    var currentTime = 0.0
    var selectedKeys = Set<TimelineKey>()
    var history = History()
    var pauses = 0, writes = 0
    func pause() { pauses += 1 }
    func changed() { writes += 1 }
SWIFT
awk '/^    func mutate\(label:/ {on=1} on {print} on && /^    }/ {exit}' Animuse/App/AppModel.swift >> "$work/Harness.swift"
echo '}' >> "$work/Harness.swift"
"$sw" -frontend -parse -target arm64-apple-ios17.0 Animuse/UI/{MultiplaneControls,FilmExposureControl,ExportPanel}.swift \
    Animuse/Render/Renderer.swift Animuse/Export/{Exporter,FrameDelivery}.swift NativeTests/FilmExposureAcceptanceTests.swift
"$sw" -swift-version 5 -module-cache-path "$work/modules" -j "${SWIFT_JOBS:-3}" \
    Animuse/Core/{Geometry,Keyframes,Scene,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Editing,Pose,IK,TimelineEditing,CelExposure,ZipWriter,ZipReader,PropFactory,HTMExport,LinkedScenes,AnimatedLayerIndex,FilmExposureRenderer}.swift \
    Animuse/App/AppModel+FilmExposure.swift "$work/Harness.swift" FilmExposureTests/{Checks,Sample}.swift -o "$work/test"
"$work/test" "$proof"
if [[ "${EXPOSURE_PIXELS:-0}" == 1 ]]; then
    if [[ -z "${EXPOSURE_BINARY:-}" ]]; then
        FRAME_OPTIMIZATION="${FRAME_OPTIMIZATION:--Onone}" bash Tools/FrameRender/build.sh "$work/animuse-render"
    fi
    python3 FilmExposureTests/pixels.py "$proof" "${EXPOSURE_BINARY:-$work/animuse-render}"
fi
