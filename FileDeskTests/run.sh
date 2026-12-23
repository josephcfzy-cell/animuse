#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/animuse-files.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
sw="${SWIFTC:-swiftc}"
"$sw" -frontend -parse -target arm64-apple-ios17.0 Animuse/UI/{FileDeskApproval,DocumentSheet,StudioHandoffSheet}.swift \
    Animuse/App/{AppModel,AppModel+IO,AppModel+FileDesk,AppModel+StudioHandoff,AnimuseApp}.swift Animuse/IO/FileDeskStorage.swift
"$sw" -swift-version 5 -module-cache-path "$work/modules" -j "${SWIFT_JOBS:-2}" \
    Animuse/Core/{Geometry,Keyframes,Scene,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Editing,Pose,IK,TimelineEditing,CelExposure,ZipWriter,ZipReader,PortableMedia}.swift \
    Animuse/IO/{DocumentLibrary,FileDeskStorage}.swift FileDeskTests/main.swift -o "$work/files"
"$work/files" "$work"
python3 -B FileDeskTests/readback.py "$work"
{
    cat FileDeskTests/LateExport.swift
    echo 'private extension AppModel {'
    sed -n '/^    func startExport(/,/^    func saveExportToPhotos(/{ /^    func saveExportToPhotos(/!p; }' Animuse/App/AppModel+IO.swift
    echo '}'
} > "$work/LateExport.swift"
"$sw" -parse-as-library -swift-version 5 -module-cache-path "$work/modules" "$work/LateExport.swift" -o "$work/late"
"$work/late" "$work"
if [[ -n "${ANIMUSE_FILE_STORAGE_EVIDENCE:-}" ]]; then
    mkdir -p "$ANIMUSE_FILE_STORAGE_EVIDENCE"
    cp "$work"/{Archive.animuse-pack,Voice.wav,Before.animuse,Restored.animuse} "$ANIMUSE_FILE_STORAGE_EVIDENCE/"
fi
