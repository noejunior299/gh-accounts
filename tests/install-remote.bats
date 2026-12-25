#!/usr/bin/env bats
# =============================================================================
# gh-accounts :: install-remote.bats
# Offline tests for pinned remote installs and SHA256SUMS verification
# =============================================================================

setup() {
    load helpers
    isolate_home
    REPO_ROOT="$(cd "${BATS_TEST_DIRNAME}/.." && pwd)"
    TEST_PREFIX="$(mktemp -d)"
    RELEASE_ROOT="$(mktemp -d)"
    REMOTE_DIR="$(mktemp -d)"
    export TEST_PREFIX RELEASE_ROOT REMOTE_DIR
    cp "${REPO_ROOT}/install.sh" "${REMOTE_DIR}/install.sh"
}

teardown() {
    [[ -n "${TEST_HOME:-}" && -d "${TEST_HOME}" ]] && rm -rf "${TEST_HOME}"
    [[ -n "${TEST_PREFIX:-}" && -d "${TEST_PREFIX}" ]] && rm -rf "${TEST_PREFIX}"
    [[ -n "${RELEASE_ROOT:-}" && -d "${RELEASE_ROOT}" ]] && rm -rf "${RELEASE_ROOT}"
    [[ -n "${REMOTE_DIR:-}" && -d "${REMOTE_DIR}" ]] && rm -rf "${REMOTE_DIR}"
}

# Build a Unix release archive and SHA256SUMS under RELEASE_ROOT/<tag>/.
make_fake_unix_release() {
    local version="${1}"
    local tag="v${version}"
    local stage_parent stage dest
    stage_parent="$(mktemp -d)"
    stage="${stage_parent}/gh-accounts-${version}"
    dest="${RELEASE_ROOT}/${tag}"

    mkdir -p "${stage}/bin" "${stage}/lib" "${stage}/completions" "${stage}/man" "${dest}"
    cp "${REPO_ROOT}/bin/gh-accounts" "${stage}/bin/gh-accounts"
    cp "${REPO_ROOT}/lib/"*.sh "${stage}/lib/"
    cp "${REPO_ROOT}/completions/gh-accounts.bash" "${stage}/completions/"
    cp "${REPO_ROOT}/completions/gh-accounts.fish" "${stage}/completions/"
    cp "${REPO_ROOT}/completions/_gh-accounts" "${stage}/completions/"
    cp "${REPO_ROOT}/man/gh-accounts.1" "${stage}/man/"
    printf '%s\n' "${version}" > "${stage}/VERSION"
    cp "${REPO_ROOT}/LICENSE" "${stage}/LICENSE"

    tar -C "${stage_parent}" -czf "${dest}/gh-accounts-${version}-unix.tar.gz" "gh-accounts-${version}"
    (
        cd "${dest}"
        sha256sum "gh-accounts-${version}-unix.tar.gz" > SHA256SUMS
    )
    rm -rf "${stage_parent}"
}

source_install_helpers() {
    # shellcheck disable=SC1091
    GH_ACCOUNTS_INSTALL_LIB_ONLY=1 source "${REPO_ROOT}/install.sh"
}

@test "install.sh defaults remote installs to v1.1.0" {
    grep -q 'GH_ACCOUNTS_VERSION="${GH_ACCOUNTS_VERSION:-v1.1.0}"' "${REPO_ROOT}/install.sh"
}

@test "install.ps1 defaults remote installs to v1.1.0" {
    grep -q 'v1.1.0' "${REPO_ROOT}/install.ps1"
    grep -q 'GH_ACCOUNTS_VERSION' "${REPO_ROOT}/install.ps1"
    grep -q 'SHA256SUMS' "${REPO_ROOT}/install.ps1"
    grep -q 'Get-FileHash -Algorithm SHA256' "${REPO_ROOT}/install.ps1"
}

@test "sha256_file matches sha256sum" {
    source_install_helpers
    local sample="${TEST_HOME}/payload"
    printf 'gh-accounts\n' > "${sample}"
    [[ "$(sha256_file "${sample}")" == "$(sha256sum "${sample}" | awk '{print $1}')" ]]
}

@test "sha256_file falls back to shasum when sha256sum is unavailable" {
    source_install_helpers
    local sample="${TEST_HOME}/payload-shasum"
    printf 'fallback\n' > "${sample}"

    local stub_bin="${TEST_HOME}/stub-bin"
    mkdir -p "${stub_bin}"
    ln -s "$(command -v shasum)" "${stub_bin}/shasum"
    ln -s "$(command -v awk)" "${stub_bin}/awk"
    ln -s "$(command -v tr)" "${stub_bin}/tr"

    local expected actual
    expected="$(shasum -a 256 "${sample}" | awk '{print $1}')"
    actual="$(PATH="${stub_bin}" sha256_file "${sample}")"
    [[ "${actual}" == "${expected}" ]]
}

@test "verify_sha256 accepts a matching SHA256SUMS entry" {
    source_install_helpers
    local archive="${TEST_HOME}/gh-accounts-1.0.0-unix.tar.gz"
    printf 'archive-bytes\n' > "${archive}"
    (
        cd "${TEST_HOME}"
        sha256sum "gh-accounts-1.0.0-unix.tar.gz" > SHA256SUMS
    )

    run verify_sha256 "${archive}" "${TEST_HOME}/SHA256SUMS"
    [[ "${status}" -eq 0 ]]
}

@test "verify_sha256 aborts when the checksum does not match" {
    source_install_helpers
    local archive="${TEST_HOME}/gh-accounts-1.0.0-unix.tar.gz"
    printf 'archive-bytes\n' > "${archive}"
    printf '%s  %s\n' "0000000000000000000000000000000000000000000000000000000000000000" \
        "gh-accounts-1.0.0-unix.tar.gz" > "${TEST_HOME}/SHA256SUMS"

    run verify_sha256 "${archive}" "${TEST_HOME}/SHA256SUMS"
    [[ "${status}" -ne 0 ]]
    [[ "${output}" == *"Checksum verification failed"* ]]
}

@test "verify_sha256 aborts when SHA256SUMS has no matching file" {
    source_install_helpers
    local archive="${TEST_HOME}/gh-accounts-1.0.0-unix.tar.gz"
    printf 'archive-bytes\n' > "${archive}"
    printf '%s  %s\n' "abcd" "other-file.tar.gz" > "${TEST_HOME}/SHA256SUMS"

    run verify_sha256 "${archive}" "${TEST_HOME}/SHA256SUMS"
    [[ "${status}" -ne 0 ]]
    [[ "${output}" == *"does not contain an entry"* ]]
}

@test "remote install downloads a local release, verifies SHA256SUMS, and installs" {
    make_fake_unix_release "1.0.0"

    run env \
        PREFIX="${TEST_PREFIX}" \
        HOME="${TEST_HOME}" \
        GH_ACCOUNTS_VERSION="v1.0.0" \
        GH_ACCOUNTS_RELEASE_BASE="${RELEASE_ROOT}" \
        bash "${REMOTE_DIR}/install.sh"
    [[ "${status}" -eq 0 ]]
    [[ "${output}" == *"Verified SHA-256 checksum"* ]]
    [[ -x "${TEST_PREFIX}/bin/gh-accounts" ]]
    [[ -f "${TEST_PREFIX}/share/gh-accounts/lib/agent.sh" ]]
    [[ -f "${TEST_PREFIX}/share/man/man1/gh-accounts.1" ]]
    [[ "$(tr -d '[:space:]' < "${TEST_PREFIX}/share/gh-accounts/VERSION")" == "1.0.0" ]]
}

@test "remote install supports overriding the pinned version" {
    make_fake_unix_release "9.9.9"

    run env \
        PREFIX="${TEST_PREFIX}" \
        HOME="${TEST_HOME}" \
        GH_ACCOUNTS_VERSION="9.9.9" \
        GH_ACCOUNTS_RELEASE_BASE="${RELEASE_ROOT}" \
        bash "${REMOTE_DIR}/install.sh"
    [[ "${status}" -eq 0 ]]
    [[ "$(tr -d '[:space:]' < "${TEST_PREFIX}/share/gh-accounts/VERSION")" == "9.9.9" ]]
}

@test "remote install aborts when SHA256SUMS verification fails" {
    make_fake_unix_release "1.0.0"
    printf '%s  %s\n' "ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff" \
        "gh-accounts-1.0.0-unix.tar.gz" > "${RELEASE_ROOT}/v1.0.0/SHA256SUMS"

    run env \
        PREFIX="${TEST_PREFIX}" \
        HOME="${TEST_HOME}" \
        GH_ACCOUNTS_VERSION="v1.0.0" \
        GH_ACCOUNTS_RELEASE_BASE="${RELEASE_ROOT}" \
        bash "${REMOTE_DIR}/install.sh"
    [[ "${status}" -ne 0 ]]
    [[ "${output}" == *"Checksum verification failed"* ]]
    [[ ! -e "${TEST_PREFIX}/bin/gh-accounts" ]]
}

@test "local checkout install does not download a release archive" {
    run env PREFIX="${TEST_PREFIX}" HOME="${TEST_HOME}" bash "${REPO_ROOT}/install.sh"
    [[ "${status}" -eq 0 ]]
    [[ "${output}" != *"Downloading gh-accounts"* ]]
    [[ -x "${TEST_PREFIX}/bin/gh-accounts" ]]
}
