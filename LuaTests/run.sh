#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
scratch=$(mktemp -d "${TMPDIR:-/tmp}/animuse-lua.XXXXXX")
trap 'rm -rf -- "$scratch"' EXIT
app="$PWD/Animuse/Scripting"
# Build one consistent snapshot, even while a developer is editing a project.
cp -R Animuse/Core "$scratch/Core"
cc=${CC:-cc}
swift=${SWIFTC:-swiftc}
"$swift" -frontend -parse -target arm64-apple-ios17.0 "$app"/*.swift Animuse/UI/DocumentSheet.swift NativeTests/LuaAcceptanceTests.swift UITests/LuaWorkbenchUITests.swift
(
  cd "$scratch"
  "$cc" -std=gnu17 -O1 -Wall -Wextra -Werror -c "$app/AnimuseLua.c"
  "$cc" -std=gnu17 -O1 -c "$app"/Lua54/*.c
  ar rcs libaml.a *.o
)
# Real C interpreter and Swift transaction, retaining AppModel's actual mutate.
# Playback, storage notifications and SwiftUI are not available on Linux.
cat > "$scratch/main.swift" <<'SWIFT'
import Foundation
final class AppModel {
    var project = Project()
    var documentEpoch = UUID()
    var revision = 0
    var currentTime = 0.0
    var selectedKeys = Set<TimelineKey>()
    var history = History()
    var pauses = 0
    func pause() { pauses += 1 }
    func changed() { revision += 1 }
SWIFT
awk '/^    func mutate\(label:/ {on=1} on {print} on && /^    }/ {exit}' Animuse/App/AppModel.swift >> "$scratch/main.swift"
echo '}' >> "$scratch/main.swift"
cat LuaTests/Checks.swift >> "$scratch/main.swift"
"$swift" -swift-version 5 -j "${SWIFT_JOBS:-2}" -module-cache-path "$scratch/modules" \
    -import-objc-header "$app/AnimuseLua.h" \
    "$scratch"/Core/{Geometry,Keyframes,Scene,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Editing,Pose,IK,TimelineEditing,CelExposure,ZipWriter,ZipReader,PropFactory,HTMExport,LinkedScenes,AnimatedLayerIndex}.swift \
    "$app"/{AppModel+Lua,LuaProgram,LuaSourceReader}.swift "$scratch/main.swift" \
    -L"$scratch" -laml -o "$scratch/test"
"$scratch/test" "$scratch" "${LUA_PROOF:-$scratch}"
if [[ "${LUA_PIXELS:-0}" == 1 ]]; then
  PYTHONDONTWRITEBYTECODE=1 python3 LuaTests/pixels.py "${LUA_PROOF:-$scratch}"
fi
