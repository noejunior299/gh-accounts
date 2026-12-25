#!/usr/bin/env bash
# =============================================================================
# gh-accounts :: install.sh
# Install gh-accounts to ${PREFIX}/{bin,share}. Defaults to /usr/local.
# =============================================================================

set -euo pipefail

PREFIX="${PREFIX:-/usr/local}"
GH_ACCOUNTS_VERSION="${GH_ACCOUNTS_VERSION:-v1.0.0}"
GH_ACCOUNTS_RELEASE_BASE="${GH_ACCOUNTS_RELEASE_BASE:-https://github.com/noejunior299/gh-accounts/releases/download}"
INSTALL_BIN_DIR="${PREFIX}/bin"
INSTALL_BIN="${INSTALL_BIN_DIR}/gh-accounts"
INSTALL_SHARE="${PREFIX}/share/gh-accounts"
INSTALL_MAN_DIR="${PREFIX}/share/man/man1"
INSTALL_BASH_COMPLETION_DIR="${PREFIX}/share/bash-completion/completions"
INSTALL_FISH_COMPLETION_DIR="${PREFIX}/share/fish/vendor_completions.d"
INSTALL_ZSH_COMPLETION_DIR="${PREFIX}/share/zsh/site-functions"

# Colors
if [[ -t 1 ]]; then
    CLR_GREEN='\033[0;32m'
    CLR_RED='\033[0;31m'
    CLR_YELLOW='\033[0;33m'
    CLR_CYAN='\033[0;36m'
    CLR_BOLD='\033[1m'
    CLR_RESET='\033[0m'
else
    CLR_GREEN='' CLR_RED='' CLR_YELLOW='' CLR_CYAN='' CLR_BOLD='' CLR_RESET=''
fi

info()    { echo -e "${CLR_CYAN}[info]${CLR_RESET}    $*"; }
success() { echo -e "${CLR_GREEN}[success]${CLR_RESET} $*"; }
warn()    { echo -e "${CLR_YELLOW}[warn]${CLR_RESET}    $*"; }
error()   { echo -e "${CLR_RED}[error]${CLR_RESET}   $*" >&2; }
die()     { error "$@"; exit 1; }

# Install an optional file. Missing sources or unwritable destinations warn
# and continue so a missing shell setup never aborts the install.
install_optional_file() {
    local src="${1}" dest_dir="${2}" dest_name="${3}"
    local dest="${dest_dir}/${dest_name}"

    if [[ ! -f "${src}" ]]; then
        warn "Optional file not found, skipping: ${src}"
        return 0
    fi

    if ! mkdir -p "${dest_dir}" 2>/dev/null; then
        warn "Could not create ${dest_dir}; skipping ${dest_name}."
        return 0
    fi

    if ! cp "${src}" "${dest}" 2>/dev/null; then
        warn "Could not install ${dest}; skipping."
        return 0
    fi

    chmod 644 "${dest}" 2>/dev/null || true
    info "Installed ${dest}"
}

# Strip a leading "v" from a release version or tag.
version_without_v() {
    local value="${1:-}"
    printf '%s\n' "${value#v}"
}

# Ensure a release tag has a leading "v".
release_tag() {
    local value="${1:-}"
    if [[ "${value}" == v* ]]; then
        printf '%s\n' "${value}"
    else
        printf 'v%s\n' "${value}"
    fi
}

# Compute a SHA-256 hex digest with sha256sum (Linux) or shasum (macOS).
sha256_file() {
    local file="${1}"
    if command -v sha256sum >/dev/null 2>&1; then
        sha256sum "${file}" | awk '{print $1}'
    elif command -v shasum >/dev/null 2>&1; then
        shasum -a 256 "${file}" | awk '{print $1}'
    else
        die "sha256sum or shasum is required to verify the download."
    fi
}

# Look up the expected digest for FILENAME in a SHA256SUMS file.
expected_checksum() {
    local sums_file="${1}" filename="${2}"
    awk -v name="${filename}" '
        {
            listed = $2
            sub(/^\*/, "", listed)
            n = split(listed, parts, "/")
            if (parts[n] == name) {
                print tolower($1)
                exit
            }
        }
    ' "${sums_file}"
}

# Abort unless ARCHIVE matches its SHA256SUMS entry.
verify_sha256() {
    local archive="${1}" sums_file="${2}"
    local filename expected actual

    [[ -f "${archive}" ]] || die "Archive not found: ${archive}"
    [[ -f "${sums_file}" ]] || die "Checksum file not found: ${sums_file}"

    filename="$(basename "${archive}")"
    expected="$(expected_checksum "${sums_file}" "${filename}")"
    [[ -n "${expected}" ]] || die "SHA256SUMS does not contain an entry for ${filename}."

    actual="$(sha256_file "${archive}")"
    actual="$(printf '%s' "${actual}" | tr '[:upper:]' '[:lower:]')"

    if [[ "${actual}" != "${expected}" ]]; then
        die "Checksum verification failed for ${filename}."
    fi
}

# Copy a local path or download a URL to DEST.
fetch_url() {
    local url="${1}" dest="${2}"

    if [[ -f "${url}" ]]; then
        cp "${url}" "${dest}"
        return 0
    fi

    if [[ "${url}" == file://* ]]; then
        local local_path="${url#file://}"
        [[ -f "${local_path}" ]] || die "Failed to read ${url}"
        cp "${local_path}" "${dest}"
        return 0
    fi

    if command -v curl >/dev/null 2>&1; then
        curl -fsSL "${url}" -o "${dest}" || die "Failed to download ${url}"
    elif command -v wget >/dev/null 2>&1; then
        wget -qO "${dest}" "${url}" || die "Failed to download ${url}"
    else
        die "curl or wget is required for remote installation."
    fi
}

# Download, verify, and extract the pinned Unix release archive.
download_release() {
    local tmp_dir tag version archive_name base archive_path sums_path extracted

    tmp_dir="$(mktemp -d)"
    tag="$(release_tag "${GH_ACCOUNTS_VERSION}")"
    version="$(version_without_v "${GH_ACCOUNTS_VERSION}")"
    archive_name="gh-accounts-${version}-unix.tar.gz"
    base="${GH_ACCOUNTS_RELEASE_BASE%/}/${tag}"
    archive_path="${tmp_dir}/${archive_name}"
    sums_path="${tmp_dir}/SHA256SUMS"

    info "Downloading gh-accounts ${tag}..." >&2
    fetch_url "${base}/${archive_name}" "${archive_path}"
    fetch_url "${base}/SHA256SUMS" "${sums_path}"
    verify_sha256 "${archive_path}" "${sums_path}"
    info "Verified SHA-256 checksum for ${archive_name}." >&2

    tar -xzf "${archive_path}" -C "${tmp_dir}" || die "Failed to extract ${archive_name}."

    extracted="${tmp_dir}/gh-accounts-${version}"
    if [[ ! -d "${extracted}" ]]; then
        local candidate
        for candidate in "${tmp_dir}"/*/; do
            [[ -d "${candidate}" ]] || continue
            extracted="${candidate%/}"
            break
        done
    fi
    [[ -n "${extracted}" && -d "${extracted}" ]] || die "Release archive did not contain a source directory."
    printf '%s\n' "${extracted}"
}

# ---------------------------------------------------------------------------
# Resolve source directory (supports piped install or local execution)
# ---------------------------------------------------------------------------
resolve_source_dir() {
    # If running from a cloned repo
    if [[ -n "${BASH_SOURCE[0]:-}" ]] && [[ -f "${BASH_SOURCE[0]}" ]]; then
        local dir
        dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
        if [[ -d "${dir}/bin" ]] && [[ -d "${dir}/lib" ]]; then
            echo "${dir}"
            return
        fi
    fi

    download_release
}

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------
main() {
    echo -e "${CLR_CYAN}"
    cat << 'EOF'
        __                                       __
  ___ _/ /  ___ _______ ___  __ _____  / /____
 / _ `/ _ \/ _ `/ __/ __/ _ \/ // / _ \/ __(_-<
 \_, /_//_/\_,_/\__/\__/\___/\_,_/_//_/\__/___/
/___/
EOF
    echo -e "${CLR_RESET}"
    echo -e "  ${CLR_BOLD}Installer${CLR_RESET}"
    echo ""

    # System-wide installs still require root. A custom PREFIX can be used
    # without root (for packaging, tests, or a user-local prefix).
    if [[ "${PREFIX}" == "/usr/local" || "${PREFIX}" == "/usr" ]] && [[ "${EUID}" -ne 0 ]]; then
        die "Please run as root: sudo bash install.sh"
    fi

    local source_dir
    source_dir="$(resolve_source_dir)"

    # Validate source
    local required
    for required in \
        bin/gh-accounts \
        lib/utils.sh \
        lib/config.sh \
        lib/account.sh \
        lib/agent.sh \
        lib/agent-worktree.sh \
        lib/backup.sh \
        lib/doctor.sh \
        VERSION; do
        if [[ ! -f "${source_dir}/${required}" ]]; then
            die "Missing required file: ${required}"
        fi
    done

    # Install shared files
    info "Installing to ${INSTALL_SHARE}/..."
    rm -rf "${INSTALL_SHARE}"
    mkdir -p "${INSTALL_SHARE}"

    cp -R "${source_dir}/lib" "${INSTALL_SHARE}/lib"
    cp "${source_dir}/VERSION" "${INSTALL_SHARE}/VERSION"
    [[ -f "${source_dir}/LICENSE" ]] && cp "${source_dir}/LICENSE" "${INSTALL_SHARE}/LICENSE"
    if [[ -d "${source_dir}/completions" ]]; then
        cp -R "${source_dir}/completions" "${INSTALL_SHARE}/completions"
    fi
    if [[ -d "${source_dir}/man" ]]; then
        cp -R "${source_dir}/man" "${INSTALL_SHARE}/man"
    fi

    chmod -R 755 "${INSTALL_SHARE}"

    # Install binary
    info "Installing CLI to ${INSTALL_BIN}..."
    mkdir -p "${INSTALL_BIN_DIR}"
    cp "${source_dir}/bin/gh-accounts" "${INSTALL_BIN}"
    chmod 755 "${INSTALL_BIN}"

    # Completions and man page use standard prefix locations. Failures are
    # non-fatal so an unconfigured shell does not block the CLI install.
    info "Installing shell completions and man page..."
    install_optional_file \
        "${source_dir}/completions/gh-accounts.bash" \
        "${INSTALL_BASH_COMPLETION_DIR}" \
        "gh-accounts"
    install_optional_file \
        "${source_dir}/completions/gh-accounts.fish" \
        "${INSTALL_FISH_COMPLETION_DIR}" \
        "gh-accounts.fish"
    if [[ -f "${source_dir}/completions/_gh-accounts" ]]; then
        install_optional_file \
            "${source_dir}/completions/_gh-accounts" \
            "${INSTALL_ZSH_COMPLETION_DIR}" \
            "_gh-accounts"
    elif [[ -f "${source_dir}/completions/gh-accounts.zsh" ]]; then
        install_optional_file \
            "${source_dir}/completions/gh-accounts.zsh" \
            "${INSTALL_ZSH_COMPLETION_DIR}" \
            "_gh-accounts"
    fi
    install_optional_file \
        "${source_dir}/man/gh-accounts.1" \
        "${INSTALL_MAN_DIR}" \
        "gh-accounts.1"

    echo ""
    success "gh-accounts installed successfully!"
    echo ""
    echo "  Run:  gh-accounts help"
    local v
    v=$(tr -d '[:space:]' < "${INSTALL_SHARE}/VERSION")
    echo "  Version: ${v}"
    echo "  Prefix:  ${PREFIX}"
    echo ""
}

# Tests can source this file with GH_ACCOUNTS_INSTALL_LIB_ONLY=1 to reuse
# the checksum helpers without running an install.
if [[ "${GH_ACCOUNTS_INSTALL_LIB_ONLY:-}" != "1" ]]; then
    main "$@"
fi
