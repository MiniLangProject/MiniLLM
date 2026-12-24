#!/usr/bin/env bash
# Package the amd64 CLI for Debian-based distributions.
set -euo pipefail
umask 022

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
version="$(cat "$repo/VERSION")"
if [[ ! "$version" =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]]; then
  echo "VERSION must contain MAJOR.MINOR.PATCH." >&2
  exit 1
fi

cli="$repo/build/linux-x64/MiniLLCli"
if [[ ! -x "$cli" ]]; then
  echo "Build the CLI first with bash scripts/linux/build.sh." >&2
  exit 1
fi
if ! LC_ALL=C readelf -h -- "$cli" | grep '^ *Machine:.*X86-64' >/dev/null; then
  echo "Expected a Linux x86-64 executable: $cli" >&2
  exit 1
fi

# Use a Linux temporary directory so the package gets the correct permissions
# even when the checkout sits on a Windows volume under WSL.
stage="$(mktemp -d)"
trap 'rm -rf -- "$stage"' EXIT
root="$stage/minillm"
# The CLI resolves its ABI library and model plugins beside the real executable.
library="$root/usr/lib/minillm"
install -Dm755 "$cli" "$library/minillm"
install -Dm644 "$(dirname "$cli")/minillm_plugin_abi.so" "$library/minillm_plugin_abi.so"
install -Dm644 "$(dirname "$cli")/libminillm_drivers.so" "$library/libminillm_drivers.so"
for source in "$repo/model-plugins/"*.ml; do
  name="${source##*/}"
  image="minillm-model-${name%.ml}.so"
  install -Dm644 "$(dirname "$cli")/model-plugins/$image" "$library/model-plugins/$image"
done
install -d "$root/usr/bin"
ln -s ../lib/minillm/minillm "$root/usr/bin/minillm"
install -Dm644 "$repo/LICENSE" "$root/usr/share/doc/minillm/copyright"
installed_size="$(du -sk "$root" | cut -f1)"
mkdir -m 755 "$root/DEBIAN"
cat > "$root/DEBIAN/control" <<EOF
Package: minillm
Version: $version
Section: utils
Priority: optional
Architecture: amd64
Maintainer: Nils Kopal <nils.kopal@hs-niederrhein.de>
Installed-Size: $installed_size
Depends: libc6 (>= 2.39)
Recommends: libgdk-pixbuf-2.0-0, libsndfile1
Homepage: https://github.com/MiniLangProject/MiniLLM
Description: Native MiniLang CLI for local GGUF chat
 MiniLLM runs compatible GGUF language models on CPUs and supported GPUs.
 Obtain model files separately and pass their path to minillm with --model.
EOF
chmod 644 "$root/DEBIAN/control"

archive="minillm_${version}_amd64.deb"
dpkg-deb --root-owner-group --build "$root" "$stage/$archive"
mkdir -p "$repo/build/packages"
install -m 644 "$stage/$archive" "$repo/build/packages/$archive"
echo "Wrote: $repo/build/packages/$archive"
