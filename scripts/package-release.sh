#!/usr/bin/env bash
# Build release archives and SHA256 checksums for a tagged gh-accounts version.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${ROOT}"

VERSION="$(tr -d '[:space:]' < VERSION)"
if [[ -z "${VERSION}" ]]; then
    echo "VERSION file is empty." >&2
    exit 1
fi

DIST_DIR="${ROOT}/dist"
STAGE_DIR="${DIST_DIR}/gh-accounts-${VERSION}"
UNIX_ARCHIVE="gh-accounts-${VERSION}-unix.tar.gz"
WINDOWS_ARCHIVE="gh-accounts-${VERSION}-windows.zip"
CHECKSUM_FILE="SHA256SUMS"

rm -rf "${DIST_DIR}"
mkdir -p "${STAGE_DIR}"

copy_common() {
    local dest="${1}"
    mkdir -p "${dest}/bin" "${dest}/lib" "${dest}/completions" "${dest}/man"
    cp bin/gh-accounts bin/gh-accounts.ps1 "${dest}/bin/"
    cp lib/*.sh lib/GhAccounts.psm1 lib/GhAccounts.psd1 "${dest}/lib/"
    cp completions/gh-accounts.bash completions/gh-accounts.fish completions/_gh-accounts "${dest}/completions/"
    cp man/gh-accounts.1 "${dest}/man/"
    cp VERSION LICENSE README.md "${dest}/"
    cp install.sh uninstall.sh install.ps1 uninstall.ps1 "${dest}/"
}

# The Windows zip ships a native bin/gh-accounts.exe launcher because winget
# only accepts .exe files as portable installers. Build it when missing.
if [[ ! -f bin/gh-accounts.exe ]]; then
    bash scripts/build-windows-launcher.sh bin/gh-accounts.exe
fi

copy_common "${STAGE_DIR}"

tar -C "${DIST_DIR}" -czf "${DIST_DIR}/${UNIX_ARCHIVE}" "gh-accounts-${VERSION}"

# Windows-only launchers: native .exe (required by winget portable packages)
# and a .cmd wrapper for cmd.exe.
cp bin/gh-accounts.exe "${STAGE_DIR}/bin/gh-accounts.exe"
cp bin/gh-accounts.cmd "${STAGE_DIR}/bin/gh-accounts.cmd"

if command -v zip >/dev/null 2>&1; then
    (cd "${DIST_DIR}" && zip -qr "${WINDOWS_ARCHIVE}" "gh-accounts-${VERSION}")
else
    echo "zip is required to build ${WINDOWS_ARCHIVE}." >&2
    exit 1
fi

(
    cd "${DIST_DIR}"
    if command -v sha256sum >/dev/null 2>&1; then
        sha256sum "${UNIX_ARCHIVE}" "${WINDOWS_ARCHIVE}" > "${CHECKSUM_FILE}"
    else
        shasum -a 256 "${UNIX_ARCHIVE}" "${WINDOWS_ARCHIVE}" > "${CHECKSUM_FILE}"
    fi
)

echo "Wrote:"
echo "  ${DIST_DIR}/${UNIX_ARCHIVE}"
echo "  ${DIST_DIR}/${WINDOWS_ARCHIVE}"
echo "  ${DIST_DIR}/${CHECKSUM_FILE}"
