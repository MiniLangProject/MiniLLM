#!/usr/bin/env bash
# Run CPU tests and optional GPU inference and media tests.
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
compiler_root="${MINILANG_HOME:-$(dirname "$repo")/MiniLangCompilerML}"
compiler="$compiler_root/build/mlc_linux_x64"
backend="${MLLM_BACKEND:-cpu}"

if [[ $# != 0 && ( $# != 6 || "$backend" == cpu ) ]]; then
  echo "Usage: $0 [VISION.gguf VISION_PROJECTOR.gguf IMAGE ASR.gguf ASR_PROJECTOR.gguf AUDIO]" >&2
  exit 2
fi

bash "$repo/scripts/linux/build.sh"
output="$repo/build/linux-x64"
options=(--no-object-pipeline --heap-reserve 24g)
if [[ "$backend" != cpu ]]; then
  output="$repo/build/linux-x64-$backend"
  options+=("-DMLLM_MINILANG_${backend^^}=1")
fi

run_test() {
  local test_name="$1"
  shift
  "$compiler" "$repo/tests/$test_name.ml" "$output/$test_name" \
    -I "$repo/build/imports" --target linux-x64 "${options[@]}"
  "$output/$test_name" "$@"
}

run_test llm_json_roundtrip
run_test llm_model_plugins
run_test llm_cpu_batch_smoke
run_test llm_generation_smoke
if [[ "${MLLM_TEST_PLAYBACK:-0}" == 1 ]]; then
  run_test llm_playback_smoke
fi
if [[ "$backend" == opencl ]]; then
  run_test llm_generation_compute
fi
if [[ "$backend" == vulkan ]]; then
  run_test llm_vulkan_smoke
fi
if [[ -n "${MLLM_TEST_MODEL:-}" && "$backend" != cpu ]]; then
  run_test llm_native_smoke "$MLLM_TEST_MODEL"
fi
if [[ $# == 6 ]]; then run_test llm_media "$@"; fi
