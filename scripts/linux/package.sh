#!/usr/bin/env bash
# Package the Linux CLI and its local native dependencies. GGUF weights are separate.
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
root="$repo/build"
backend="${MLLM_BACKEND:-cpu}"
case "$backend" in
  cpu) bin="$root/linux-x64"; suffix="" ;;
  vulkan|cuda) bin="$root/linux-x64-$backend"; suffix="-$backend" ;;
  *) echo "MLLM_BACKEND must be cpu, vulkan or cuda" >&2; exit 1 ;;
esac
license="${MLLM_LLAMA_SOURCE:-$root/deps/llama.cpp}/LICENSE"
packages="$root/packages"
mkdir -p "$packages"
[[ -x "$bin/MiniLLCli" && -f "$bin/libminilang_llm.so" && -f "$license" ]] || {
  echo "Build the Linux bridge and MiniLLCli before packaging" >&2
  exit 1
}
stage="$(mktemp -d "$packages/.linux-x64$suffix.XXXXXXXX")"
trap 'rm -rf -- "$stage"' EXIT
mkdir "$stage/MiniLLM-linux-x64$suffix"
target="$stage/MiniLLM-linux-x64$suffix"
cp "$bin/MiniLLCli" "$bin/libminilang_llm.so" "$target/"
cp -L "$bin/"lib*.so* "$target/"
cp "$license" "$target/LLAMA_CPP_LICENSE"
cp "$repo/LICENSE" "$target/MINILLM_LICENSE"
cat > "$target/README.txt" <<'EOF'
Place a GGUF model outside this package, then run:
  LD_LIBRARY_PATH=. ./MiniLLCli --model /path/to/model.gguf --cpu
Omit --cpu when this package has a GPU backend and a compatible GPU.
For image or audio input, also pass --projector /path/to/mmproj.gguf.
Model weights are distributed separately under their own licenses.
See MINILLM_LICENSE and LLAMA_CPP_LICENSE.
EOF
archive="$packages/MiniLLM-linux-x64$suffix.tar.gz"
tar -C "$stage" -czf "$archive" "MiniLLM-linux-x64$suffix"
echo "Wrote: $archive"
