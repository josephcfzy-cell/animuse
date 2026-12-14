#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"/..
t=$(mktemp -d "${TMPDIR:-/tmp}/desk.XXXXXX")
trap 'rm -rf -- "$t"' EXIT
export TMPDIR="$t"
"${SWIFTC:-swiftc}" -swift-version 5 -parse-as-library -module-cache-path "$t/modules" Animuse/Core/EditorDesk.swift EditorDeskTests/main.swift -o "$t/test"
"$t/test"
