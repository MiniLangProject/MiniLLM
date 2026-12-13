#!/usr/bin/env bash
# Build the native MiniLang inference CLI.
set -euo pipefail

exec bash "$(dirname "${BASH_SOURCE[0]}")/build_cli.sh" "$@"
