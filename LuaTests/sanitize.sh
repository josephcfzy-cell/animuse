#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
scratch=$(mktemp -d "${TMPDIR:-/tmp}/animuse-aml.XXXXXX")
trap 'rm -rf -- "$scratch"' EXIT
app="$PWD/Animuse/Scripting"
"${CC:-cc}" -std=gnu17 -O1 -g -fno-omit-frame-pointer -fsanitize=address,undefined \
    -I"$app" LuaTests/runtime.c "$app/AnimuseLua.c" "$app"/Lua54/*.c -lm -o "$scratch/test"
UBSAN_OPTIONS=halt_on_error=1 ASAN_OPTIONS="${ASAN_OPTIONS:-}:halt_on_error=1" "$scratch/test"
