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
options=(--no-object-pipeline --heap-reserve 24g)
backend="${MLLM_BACKEND:-cpu}"
case "$backend" in
  cpu) output="$repo/build/linux-x64" ;;
  vulkan|cuda|opencl)
    output="$repo/build/linux-x64-$backend"
    options+=("-DMLLM_MINILANG_${backend^^}=1")
    ;;
  *) echo "MLLM_BACKEND must be cpu, vulkan, cuda or opencl." >&2; exit 1 ;;
esac
mkdir -p "$imports" "$output"
cp -R "$compiler_root/std/." "$imports/"
cp "$repo/std/"*.ml "$imports/"
awk '
  BEGIN { printf "package std.llm_generation_source\nfunction source() return \"" }
  { gsub(/\\/, "\\\\\\\\"); gsub(/"/, "\\\""); printf "%s\\n", $0 }
  END { print "\" end function" }
' "$repo/kernels/generation.cl" > "$imports/llm_generation_source.ml"
awk '
  BEGIN { printf "package std.llm_generator_assets\nfunction csv() return \"" }
  { gsub(/\r$/, ""); printf "%s\\n", $0 }
  END { print "\" end function" }
' "$repo/scripts/generators.csv" "$repo/scripts/nemotron-assets.csv" > "$imports/llm_generator_assets.ml"

if [[ "$backend" == opencl ]]; then
  awk '
    BEGIN { printf "package std.llm_device_source\nfunction source() return \"" }
    { gsub(/\\/, "\\\\\\\\"); gsub(/"/, "\\\""); printf "%s\\n", $0 }
    END { print "\" end function" }
  ' "$repo/kernels/decoder.cl" > "$imports/llm_device_source.ml"
elif [[ "$backend" == cuda ]]; then
  arch="${MLLM_CUDA_ARCH:-compute_52}"
  [[ "$arch" =~ ^compute_[0-9]+$ ]] || { echo "Invalid CUDA architecture: $arch" >&2; exit 1; }
  tools="$repo/build/cuda-tools"
  mkdir -p "$tools"
  "$compiler" "$repo/scripts/compile_cuda.ml" "$tools/compile_cuda" -I "$repo/build/imports" --target linux-x64
  nvrtc_lib="${MINILLM_NVRTC_LIB:-}"
  if [[ -n "$nvrtc_lib" ]]; then
    export LD_LIBRARY_PATH="$nvrtc_lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
  fi
  "$tools/compile_cuda" "$repo/kernels/decoder.cl" "$imports/llm_cuda_program.ml" "$arch"
fi
bash "$repo/scripts/linux/build-model-plugins.sh" "$compiler" "$repo/build/imports" "$output"
"$compiler" "$repo/apps/MiniLLCli.ml" "$output/MiniLLCli" \
  -I "$repo/build/imports" --target linux-x64 "${options[@]}"
echo "Wrote: $output/MiniLLCli"
