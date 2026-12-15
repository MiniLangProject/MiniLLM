#!/usr/bin/env bash
# Install optional local model weights on Linux x86_64.
set -euo pipefail

model="${1:-}"
case "$model" in
  flux3|sd35|drama3|all) ;;
  *) echo "Usage: $0 flux3|sd35|drama3|all" >&2; exit 2 ;;
esac
base="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
root="$base/build/generators"
if [[ -x "$base/MiniLLCli" ]]; then root="$base/generators"; fi
root="${MINILLM_GENERATORS:-$root}"
mkdir -p "$root"

fetch_asset() {
  local url="$1" path="$root/$2" hash="$3"
  if [[ -f "$path" ]]; then
    echo "$hash  $path" | sha256sum --check
    return
  fi
  curl --fail --location --proto '=https' --retry 4 --continue-at - --output "$path.part" "$url"
  if ! echo "$hash  $path.part" | sha256sum --check; then
    rm -f -- "$path.part"
    exit 1
  fi
  mv -n -- "$path.part" "$path"
}

while IFS=, read -r key name url sha; do
  [[ "$key" != Model && ( "$model" == all || "$key" == "$model" ) ]] || continue
  fetch_asset "$url" "$name" "$sha"
done < "$base/scripts/generators.csv"
echo "$model ready in $root"
