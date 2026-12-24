#!/usr/bin/env bash
# Package the Linux CLI. GGUF weights are separate.
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
root="$repo/build"
backend="${MLLM_BACKEND:-all}"
case "$backend" in
  all) bin="$root/linux-x64"; suffix="" ;;
  cpu|vulkan|cuda|opencl) bin="$root/linux-x64-$backend"; suffix="-$backend" ;;
  *) echo "MLLM_BACKEND must be all, cpu, vulkan, cuda or opencl" >&2; exit 1 ;;
esac
packages="$root/packages"
mkdir -p "$packages"
[[ -x "$bin/MiniLLCli" ]] || {
  echo "Build MiniLLCli before packaging" >&2
  exit 1
}
stage="$(mktemp -d "$packages/.linux-x64$suffix.XXXXXXXX")"
trap 'rm -rf -- "$stage"' EXIT
mkdir "$stage/MiniLLM-linux-x64$suffix"
target="$stage/MiniLLM-linux-x64$suffix"
cp "$bin/MiniLLCli" "$target/"
cp "$bin/minillm_plugin_abi.so" "$target/"
cp "$bin/VERSION" "$target/"
if [[ "$backend" != cpu ]]; then cp "$bin/libminillm_drivers.so" "$target/"; fi
mkdir "$target/model-plugins"
for source in "$repo/model-plugins/"*.ml; do
  name="${source##*/}"
  cp "$bin/model-plugins/minillm-model-${name%.ml}.so" "$target/model-plugins/"
done
cp "$repo/LICENSE" "$target/MINILLM_LICENSE"
mkdir -p "$target/scripts/linux"
cp "$repo/scripts/generators.csv" "$target/scripts/"
cp "$repo/scripts/linux/setup-generators.sh" "$target/scripts/linux/"
cat > "$target/README.txt" <<'EOF'
Place a GGUF model outside this package, then run:
  ./MiniLLCli --model /path/to/model.gguf --cpu
Run ./MiniLLCli --devices to list compatible GPU devices.
Local image and speech generation uses the GPU OpenCL driver and optional model files.
Run bash scripts/linux/setup-generators.sh flux3 (or sd35, drama3, all).
For the optional FLUX INT8 variant on NVIDIA GPUs with compute capability
8.0 or later, use bash scripts/linux/setup-generators.sh flux3-int8
and ./MiniLLCli --generate flux3-int8 with your normal image options.
Use --generate sd35-int8 on the same GPUs with the standard sd35 files.
See ./MiniLLCli --help for generation options.
Model weights are distributed separately under their own licenses.
See MINILLM_LICENSE.
EOF
archive="$packages/MiniLLM-linux-x64$suffix.tar.gz"
tar -C "$stage" -czf "$archive" "MiniLLM-linux-x64$suffix"
echo "Wrote: $archive"
