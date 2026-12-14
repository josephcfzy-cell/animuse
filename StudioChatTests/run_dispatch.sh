#!/usr/bin/env bash
# Fast, offline function-call and routing checks. The complete reviewed editor,
# document library, queue and exporter are covered separately in run.sh.
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
scratch=$(mktemp -d "${TMPDIR:-/tmp}/animuse-dispatch.XXXXXX")
trap 'rm -rf -- "$scratch"' EXIT
export TMPDIR="$scratch" CLANG_MODULE_CACHE_PATH="$scratch/clang"
{
  # Compile the actual local request types, validator and parser. Exclude
  # queue settings application and the subsequent project-dependent review.
  sed '/^    enum Problem: LocalizedError/,$d; /^        func applying(/,/^        }/d' Animuse/App/AppModel+StudioRun.swift
  echo '}'
  sed -n '/^public enum PlannerError:/,/^}/p' Animuse/AI/Planner.swift
  echo 'enum StudioPhrases {'
  sed -n '/^    static func match(/,/^    }/p' Animuse/AI/StudioPhrases.swift
  echo '}'
  echo 'enum StudioBridge {'
  sed -n '/^    static func automatic(/,/^    }/p' Animuse/AI/StudioBridge.swift
  echo '}'
} > "$scratch/LocalRequests.swift"
cat > "$scratch/DispatchRunner.swift" <<'SWIFT'
import Foundation
@main struct StudioChatTests {
    static var total = 0
    static var failures = [String]()
    static func check(_ result:Bool,_ label:String) {
        total += 1
        if !result { failures.append(label); print("FAIL: " + label) }
    }
    static func main() async throws {
        try await dispatchWireCases()
        if !failures.isEmpty { exit(1) }
    }
}
SWIFT
"${SWIFTC:-swiftc}" -parse-as-library -swift-version 5 -module-cache-path "$scratch/modules" -DANIMUSE_DISPATCH_WIRE \
  Animuse/AI/CloudWire.swift Animuse/App/StudioDispatch.swift StudioChatTests/DispatchTest.swift \
  "$scratch/LocalRequests.swift" "$scratch/DispatchRunner.swift" -o "$scratch/dispatch"
"$scratch/dispatch"
