#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
temp="$(mktemp -d)"
trap 'rm -rf "$temp"' EXIT
swiftc Animuse/AI/CloudWire.swift Animuse/Core/DiagLog.swift CloudDiagnosticsTests/main.swift -o "$temp/cloud-diagnostics"
"$temp/cloud-diagnostics"
