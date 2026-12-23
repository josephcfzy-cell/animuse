#!/usr/bin/env bash
set -euo pipefail
root="$(cd -- "$(dirname -- "$0")/.." && pwd)"
work="$(mktemp -d "${TMPDIR:-/tmp}/animuse-mix.XXXXXX")"
trap 'rm -rf -- "$work"' EXIT
swift="${SWIFTC:-swiftc}"
cp "$root/AudioMixerTests/PackHost.swift" "$work/PackHost.swift"
echo 'extension PackHost {' >> "$work/PackHost.swift"
awk '/^    func importPack\(from url:/ {on=1} on {print} on && /^    }/ {exit}' \
    "$root/Animuse/App/AppModel+Documents.swift" >> "$work/PackHost.swift"
echo '}' >> "$work/PackHost.swift"
"$swift" -frontend -parse -target arm64-apple-ios17.0 \
    "$root"/Animuse/{UI/{ExportPanel,AudioMixerSheet},Audio/AudioMixFiles,IO/ProjectStore,App/AppModel+Documents}.swift \
    "$root"/UITests/AudioMixerUITests.swift "$root"/NativeTests/MixAutomationAcceptanceTests.swift
"$swift" -swift-version 5 -module-cache-path "$work/modules" -j "${SWIFT_JOBS:-3}" \
    "$root"/Animuse/Core/{Geometry,Keyframes,Scene,Project,RigSets,Multiplane,PathTools,VectorPointAnimation,Editing,Pose,IK,TimelineEditing,CelExposure,ZipWriter,ZipReader,PortableMedia}.swift \
    "$root"/Animuse/Audio/{VoiceSamples,AudioMixEngine}.swift "$root/Animuse/IO/DocumentLibrary.swift" \
    "$root"/Animuse/Export/{BatchRenderQueue,BatchCheckpoint,BatchProjectInput}.swift \
    "$work/PackHost.swift" "$root/AudioMixerTests/Automation.swift" "$root/AudioMixerTests/main.swift" -o "$work/mixer"
"$work/mixer" "$work" "$@"
python3 -B "$root/AudioMixerTests/readback.py" "$work/Automation"
if [[ -n "${MIX_AUTOMATION_OUTPUT:-}" ]]; then
    mkdir -p "$MIX_AUTOMATION_OUTPUT"
    proof="$(mktemp -d "$MIX_AUTOMATION_OUTPUT/Automation.XXXXXX")"
    cp "$work"/Automation/{Mix.wav,Static.wav,Again.wav,Mix.animuse-pack,Draft.animuse-pack,Submix*.wav,Submix*.animuse-pack,Stretch*.wav,Stretch*.animuse-pack} "$proof/"
    echo "S04 proof: $proof"
fi
