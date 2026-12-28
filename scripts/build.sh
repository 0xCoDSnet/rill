#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC_DIR="$ROOT_DIR/src"
OBJ_DIR="$ROOT_DIR/bin/obj"
OUT_BIN="$ROOT_DIR/bin/rill"

mkdir -p "$OBJ_DIR"
rm -f "$OBJ_DIR"/*.o "$OUT_BIN"

shopt -s nullglob
asm_files=("$SRC_DIR"/*.s)
if [[ ${#asm_files[@]} -eq 0 ]]; then
    echo "build error: no .s files found in $SRC_DIR" >&2
    exit 1
fi

obj_files=()
for src_file in "${asm_files[@]}"; do
    base_name="$(basename "$src_file" .s)"
    obj_file="$OBJ_DIR/${base_name}.o"
    as --64 -o "$obj_file" "$src_file"
    obj_files+=("$obj_file")
done

ld -static -nostdlib -o "$OUT_BIN" "${obj_files[@]}"

if [[ ! -x "$OUT_BIN" ]]; then
    echo "build error: $OUT_BIN is missing or not executable" >&2
    exit 1
fi
