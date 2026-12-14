#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
python3 -B docs/check-parity-matrix.py
python3 -B docs/test-parity-gates.py
python3 -B docs/test-feature-promotions.py
python3 -B Stage22Tests/verify.py
python3 -B Stage23Tests/verify.py
if [[ "${1:-}" == --source-only ]]; then exit 0; fi
for tool in swiftc xcodebuild xcodegen xcrun; do
  if ! command -v "$tool" >/dev/null; then echo "Full Stage 23 acceptance requires $tool on macOS." >&2; exit 2; fi
done
for suite in LocalRig RigidStage ClothStage MaskStack SVGImport StereoDelivery FilmExposure; do bash "$suite"Tests/run.sh; done
bash PointGroupTests/run.sh
bash MotionTrackingTests/run.sh
bash StudioChatTests/run.sh
bash MohoExchangeTests/run.sh
xcodegen generate
destination=${ANIMUSE_DESTINATION:-}
if [[ -z "$destination" ]]; then
  id=$(xcrun simctl list devices available -j | python3 -c '
import json,sys
available=json.load(sys.stdin)["devices"]
phones=[d for runtime,devices in available.items() if ".iOS-" in runtime for d in devices if "iPhone" in d["name"] and d["isAvailable"]]
if not phones: raise SystemExit("An available iOS simulator is required")
print(next((p for p in phones if p["state"]=="Booted"),phones[-1])["udid"])')
  destination="platform=iOS Simulator,id=$id"
fi
xcodebuild -project Animuse.xcodeproj -scheme AnimuseAcceptance -destination "$destination" \
  -only-testing:AnimuseNativeTests/Stage22AcceptanceTests -only-testing:AnimuseNativeTests/Stage23AcceptanceTests CODE_SIGNING_ALLOWED=NO test
