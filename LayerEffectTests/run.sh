#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d "${TMPDIR:-/tmp}/animuse-fx.XXXXXXXX")
trap 'rm -rf -- "$tmp"' EXIT
out="${FX_OUTPUT:-$tmp/L11}"
mkdir -p "$out"
{
    sed '/^\/\/ MARK: - Copy \/ paste/,$d' Animuse/Core/Editing.swift
    echo 'extension AppModel {'
    sed -n '/^    \/\/ MARK: - Layer look/,/^    func setTextContent(/{ /^    func setTextContent(/!p; }' Animuse/App/AppModel+Scene.swift
    echo '}'
} > "$tmp/Controller.swift"
sw="${SWIFTC:-swiftc}"
"$sw" -frontend -parse -target arm64-apple-ios17.0 Animuse/UI/PropertiesPanel.swift Animuse/App/AppModel+Scene.swift \
    Animuse/Render/{AssetCache,Renderer,RenderInputs}.swift Animuse/Export/{Exporter,StandaloneSVG}.swift
"$sw" -swift-version 5 -module-cache-path "$tmp/modules" -j "${SWIFT_JOBS:-2}" \
    Animuse/Core/{Geometry,Keyframes,Pose,Project,PaintStyleEdit,RigSets,Multiplane,PathTools,VectorPointAnimation,Scene,IK,PropFactory,HTMExport,LayerComps,ZipWriter,ZipReader,VectorOutlineEdit}.swift \
    Animuse/Export/{LayerCompArchive,FrameBitmap,FrameJPEG,FrameDelivery,StandaloneSVG}.swift \
    Animuse/Render/RenderInputs.swift "$tmp/Controller.swift" LayerEffectTests/{Host,LayerEffectFixture}.swift -o "$tmp/check"
"$tmp/check" "$out"
if [[ "${FX_PIXELS:-0}" == 1 ]]; then
  python3 -B LayerEffectTests/output.py "$out" Editor
fi
