#!/usr/bin/env bash
# Build the shared runtime ABI and the model libraries for a Linux build.
set -euo pipefail

source_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../model-plugins" && pwd)"
compiler="$1"
imports="$2"
destination="$3/model-plugins"
mkdir -p "$destination"

"$compiler" "$source_dir/abi/host.ml" "$imports/minillm_plugin_abi.so" --target linux-x64 --emit library
for plugin in "$source_dir/"*.ml; do
  filename="${plugin##*/}"
  "$compiler" "$plugin" "$destination/minillm-model-${filename%.ml}.so" --target linux-x64 --emit library
done
