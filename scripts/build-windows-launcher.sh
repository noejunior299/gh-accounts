#!/usr/bin/env bash
# Cross-compile the native Windows launcher (bin/gh-accounts.exe) with mingw-w64.
#
# winget only accepts .exe files as portable installers, so the Windows zip
# ships this launcher next to bin/gh-accounts.ps1. The build is deterministic
# for a given compiler version: no timestamps are embedded.
#
# Usage:
#   bash scripts/build-windows-launcher.sh [output-path]
#
# Environment:
#   MINGW_CC   cross compiler (default: x86_64-w64-mingw32-gcc)
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CC="${MINGW_CC:-x86_64-w64-mingw32-gcc}"
OUT="${1:-${ROOT}/bin/gh-accounts.exe}"
SRC="${ROOT}/src/windows-launcher/gh-accounts.c"

if ! command -v "${CC}" >/dev/null 2>&1; then
    echo "${CC} not found. Install mingw-w64 (Debian/Ubuntu: sudo apt-get install mingw-w64)." >&2
    exit 1
fi

mkdir -p "$(dirname "${OUT}")"

# -municode:   wmain entry point (arguments arrive as UTF-16)
# -static:     no dependency on mingw runtime DLLs
# --no-insert-timestamp: reproducible PE header
"${CC}" -municode -O2 -s -static -Wall -Wextra -Werror \
    -Wl,--no-insert-timestamp \
    -o "${OUT}" "${SRC}"

echo "Built ${OUT}"
