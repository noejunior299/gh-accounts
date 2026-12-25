#!/usr/bin/env bats
# =============================================================================
# gh-accounts :: install.bats
# Tests for install.sh / uninstall.sh into a temporary PREFIX
# =============================================================================

setup() {
    load helpers
    isolate_home
    REPO_ROOT="$(cd "${BATS_TEST_DIRNAME}/.." && pwd)"
    TEST_PREFIX="$(mktemp -d)"
    export TEST_PREFIX
    export PREFIX="${TEST_PREFIX}"
}

teardown() {
    [[ -n "${TEST_HOME:-}" && -d "${TEST_HOME}" ]] && rm -rf "${TEST_HOME}"
    [[ -n "${TEST_PREFIX:-}" && -d "${TEST_PREFIX}" ]] && rm -rf "${TEST_PREFIX}"
}

@test "install.sh validates agent library modules" {
    grep -q 'lib/agent.sh' "${REPO_ROOT}/install.sh"
    grep -q 'lib/agent-worktree.sh' "${REPO_ROOT}/install.sh"
}

@test "install.sh installs agent libraries, completions, and man page" {
    run env PREFIX="${TEST_PREFIX}" HOME="${TEST_HOME}" bash "${REPO_ROOT}/install.sh"
    [[ "${status}" -eq 0 ]]

    [[ -x "${TEST_PREFIX}/bin/gh-accounts" ]]
    [[ -f "${TEST_PREFIX}/share/gh-accounts/lib/agent.sh" ]]
    [[ -f "${TEST_PREFIX}/share/gh-accounts/lib/agent-worktree.sh" ]]
    [[ -f "${TEST_PREFIX}/share/gh-accounts/lib/utils.sh" ]]
    [[ -f "${TEST_PREFIX}/share/gh-accounts/VERSION" ]]

    [[ -f "${TEST_PREFIX}/share/bash-completion/completions/gh-accounts" ]]
    [[ -f "${TEST_PREFIX}/share/fish/vendor_completions.d/gh-accounts.fish" ]]
    [[ -f "${TEST_PREFIX}/share/zsh/site-functions/_gh-accounts" ]]
    [[ -f "${TEST_PREFIX}/share/man/man1/gh-accounts.1" ]]

    grep -q 'accounts' "${TEST_PREFIX}/share/man/man1/gh-accounts.1"
}

@test "install.sh fails when a required agent library is missing" {
    local fake_src
    fake_src="$(mktemp -d)"
    mkdir -p "${fake_src}/bin" "${fake_src}/lib"
    cp "${REPO_ROOT}/install.sh" "${fake_src}/install.sh"
    cp "${REPO_ROOT}/bin/gh-accounts" "${fake_src}/bin/gh-accounts"
    cp "${REPO_ROOT}/VERSION" "${fake_src}/VERSION"
    # Copy every lib except agent-worktree.sh
    local lib
    for lib in utils.sh config.sh account.sh agent.sh backup.sh doctor.sh; do
        cp "${REPO_ROOT}/lib/${lib}" "${fake_src}/lib/${lib}"
    done

    run env PREFIX="${TEST_PREFIX}" HOME="${TEST_HOME}" bash "${fake_src}/install.sh"
    [[ "${status}" -ne 0 ]]
    [[ "${output}" == *"lib/agent-worktree.sh"* ]]

    rm -rf "${fake_src}"
}

@test "install.sh skips missing optional completions without failing" {
    local fake_src
    fake_src="$(mktemp -d)"
    mkdir -p "${fake_src}/bin" "${fake_src}/lib" "${fake_src}/man"
    cp "${REPO_ROOT}/install.sh" "${fake_src}/install.sh"
    cp "${REPO_ROOT}/bin/gh-accounts" "${fake_src}/bin/gh-accounts"
    cp "${REPO_ROOT}/VERSION" "${fake_src}/VERSION"
    cp "${REPO_ROOT}/lib/"*.sh "${fake_src}/lib/"
    cp "${REPO_ROOT}/man/gh-accounts.1" "${fake_src}/man/gh-accounts.1"

    run env PREFIX="${TEST_PREFIX}" HOME="${TEST_HOME}" bash "${fake_src}/install.sh"
    [[ "${status}" -eq 0 ]]
    [[ -x "${TEST_PREFIX}/bin/gh-accounts" ]]
    [[ -f "${TEST_PREFIX}/share/man/man1/gh-accounts.1" ]]
    [[ ! -f "${TEST_PREFIX}/share/bash-completion/completions/gh-accounts" ]]

    rm -rf "${fake_src}"
}

@test "uninstall.sh removes CLI, libraries, completions, and man page" {
    env PREFIX="${TEST_PREFIX}" HOME="${TEST_HOME}" bash "${REPO_ROOT}/install.sh" >/dev/null

    run env PREFIX="${TEST_PREFIX}" HOME="${TEST_HOME}" bash "${REPO_ROOT}/uninstall.sh"
    [[ "${status}" -eq 0 ]]

    [[ ! -e "${TEST_PREFIX}/bin/gh-accounts" ]]
    [[ ! -e "${TEST_PREFIX}/share/gh-accounts" ]]
    [[ ! -e "${TEST_PREFIX}/share/bash-completion/completions/gh-accounts" ]]
    [[ ! -e "${TEST_PREFIX}/share/fish/vendor_completions.d/gh-accounts.fish" ]]
    [[ ! -e "${TEST_PREFIX}/share/zsh/site-functions/_gh-accounts" ]]
    [[ ! -e "${TEST_PREFIX}/share/man/man1/gh-accounts.1" ]]
}

@test "install.sh copies completions and man page into the share directory" {
    env PREFIX="${TEST_PREFIX}" HOME="${TEST_HOME}" bash "${REPO_ROOT}/install.sh" >/dev/null

    [[ -f "${TEST_PREFIX}/share/gh-accounts/completions/gh-accounts.bash" ]]
    [[ -f "${TEST_PREFIX}/share/gh-accounts/completions/gh-accounts.fish" ]]
    [[ -f "${TEST_PREFIX}/share/gh-accounts/completions/_gh-accounts" ]]
    [[ -f "${TEST_PREFIX}/share/gh-accounts/man/gh-accounts.1" ]]
}
