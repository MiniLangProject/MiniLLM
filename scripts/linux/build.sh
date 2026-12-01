#!/usr/bin/env bash
# Build the in-process bridge on Linux x86_64 with CPU or a GPU backend.
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
root="$repo/build"
source="${MLLM_LLAMA_SOURCE:-$root/deps/llama.cpp}"
backend="${MLLM_BACKEND:-cpu}"
case "$backend" in
  cpu) output="$root/linux-x64"; vulkan=OFF; cuda=OFF ;;
  vulkan) output="$root/linux-x64-vulkan"; vulkan=ON; cuda=OFF ;;
  cuda) output="$root/linux-x64-cuda"; vulkan=OFF; cuda=ON ;;
  *) echo "MLLM_BACKEND must be cpu, vulkan or cuda" >&2; exit 1 ;;
esac
llama_build="$output/llama-build"
mkdir -p "$root/deps" "$output"

if [[ ! -f "$source/include/llama.h" ]]; then
  git clone --depth 1 --branch b12870 https://github.com/ggml-org/llama.cpp.git "$source"
fi
revision="$(git -C "$source" rev-parse --short=7 HEAD)"
[[ "$revision" == c2d2fc6 ]] || { echo "Expected llama.cpp b12870 (c2d2fc6), found $revision" >&2; exit 1; }

cmake -S "$source" -B "$llama_build" -G Ninja \
  -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=ON \
  -DLLAMA_BUILD_COMMON=OFF -DLLAMA_BUILD_TOOLS=OFF -DLLAMA_BUILD_MTMD=ON \
  -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_EXAMPLES=OFF -DLLAMA_BUILD_SERVER=OFF \
  -DLLAMA_BUILD_APP=OFF -DMTMD_VIDEO=OFF -DGGML_NATIVE=OFF \
  -DGGML_BACKEND_DL=ON -DGGML_VULKAN="$vulkan" -DGGML_CUDA="$cuda"
cmake --build "$llama_build" --target mtmd -j "${MLLM_BUILD_JOBS:-4}"

g++ -std=c++17 -O2 -fPIC -shared \
  -I"$repo/native/include" -I"$source/include" \
  -I"$source/ggml/include" -I"$source/tools/mtmd" \
  "$repo/native/minilang_llm.cpp" -o "$output/libminilang_llm.so" \
  "$llama_build/bin/libmtmd.so.1.1.0" \
  "$llama_build/bin/libllama.so.1.1.0" \
  "$llama_build/bin/libggml.so.1.1.1" \
  "$llama_build/bin/libggml-base.so.1.1.1" \
  -Wl,-rpath,'$ORIGIN'
cp -L "$llama_build/bin/"*.so* "$output/"
echo "Wrote: $output/libminilang_llm.so"
