#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/animuse-film-planner.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
sources=()
while IFS= read -r -d '' path; do sources+=("$path"); done < <(
  find Animuse/Core Animuse/Character Animuse/AI -name '*.swift' ! -name FoundationModelsPlanner.swift -print0
)
"${SWIFTC:-swiftc}" -parse-as-library -swift-version 5 -module-cache-path "$work/modules" -j "${SWIFT_JOBS:-4}" -o "$work/tests" "${sources[@]}" Animuse/App/AppModel+FilmPlanner.swift FilmPlannerTests/main.swift
"$work/tests"
