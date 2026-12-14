#!/usr/bin/env bash
# Compile the MiniLang CLI using a separate MiniLang checkout.
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
compiler_root="${MINILANG_HOME:-$(dirname "$repo")/MiniLangCompilerML}"
compiler="$compiler_root/build/mlc_linux_x64"
[[ -x "$compiler" && -f "$compiler_root/std/fs.ml" ]] || {
  echo "MiniLang compiler not found. Set MINILANG_HOME to its checkout." >&2
  exit 1
}
imports="$repo/build/imports/std"
options=(--heap-reserve 24g)
case "${MLLM_BACKEND:-cpu}" in
  cpu) output="$repo/build/linux-x64" ;;
  vulkan)
    output="$repo/build/linux-x64-vulkan"
    options+=(-DMLLM_MINILANG_VULKAN=1)
    ;;
  *) echo "MLLM_BACKEND must be cpu or vulkan." >&2; exit 1 ;;
esac
mkdir -p "$imports" "$output"
cp -R "$compiler_root/std/." "$imports/"
cp "$repo/std/"*.ml "$imports/"
"$compiler" "$repo/apps/MiniLLCli.ml" "$output/MiniLLCli" \
  -I "$repo/build/imports" --target linux-x64 "${options[@]}"
echo "Wrote: $output/MiniLLCli"
