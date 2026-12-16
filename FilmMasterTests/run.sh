#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
scratch="$(mktemp -d "${TMPDIR:-/tmp}/animuse-master-test.XXXXXXXX")"
trap 'rm -rf -- "$scratch"' EXIT
export PYTHONDONTWRITEBYTECODE=1
target="${MASTER_OUTPUT:-$scratch/demo}"
if [[ -e "$target" ]]; then echo "Use a new MASTER_OUTPUT folder." >&2; exit 2; fi
swift="${SWIFTC:-swiftc}"
"$swift" -frontend -parse -target arm64-apple-ios17.0 Animuse/{UI/{ProductionTimelineSheet,FilmMasterSheet},Export/{NativeFilmMaster,FilmMasterMedia},App/AppModel+FilmMaster}.swift NativeTests/FilmMasterAcceptanceTests.swift
python3 FilmMasterTests/verify.py make "$target"
if [[ -z "${MASTER_TEST_BIN:-}" ]]; then
    MASTER_TEST_BIN="$scratch/check"
    bash FilmMasterTests/build.sh "$MASTER_TEST_BIN"
fi
"$MASTER_TEST_BIN" "$target"
if [[ -z "${REEL_BIN:-}" ]]; then
    REEL_BIN="$scratch/animuse-reel"
    bash Tools/ReelRender/build.sh "$REEL_BIN"
fi
python3 FilmMasterTests/verify.py "$REEL_BIN" "$target"
python3 FilmMasterTests/Recovery.py "$REEL_BIN" "$target/Master.animuse-pack" "$target/recovery-proof"
python3 FilmMasterTests/RationalRecovery.py "$REEL_BIN" "$target/rational-recovery-proof"
python3 FilmMasterTests/WeldedDelivery.py "$REEL_BIN" "$target/welded-fill-proof"
