#!/usr/bin/env bats
# =============================================================================
# gh-accounts :: zsh-completion.bats
# Tests for the zsh completion script and installer wiring
# =============================================================================

setup() {
    load helpers
    isolate_home
    REPO_ROOT="$(cd "${BATS_TEST_DIRNAME}/.." && pwd)"
    TEST_PREFIX="$(mktemp -d)"
    export TEST_PREFIX
    export PREFIX="${TEST_PREFIX}"
    COMPLETION="${REPO_ROOT}/completions/_gh-accounts"
}

teardown() {
    [[ -n "${TEST_HOME:-}" && -d "${TEST_HOME}" ]] && rm -rf "${TEST_HOME}"
    [[ -n "${TEST_PREFIX:-}" && -d "${TEST_PREFIX}" ]] && rm -rf "${TEST_PREFIX}"
}

@test "completions/_gh-accounts exists" {
    [[ -f "${COMPLETION}" ]]
}

@test "completions/_gh-accounts starts with #compdef gh-accounts" {
    local first
    first="$(head -n 1 "${COMPLETION}")"
    [[ "${first}" == "#compdef gh-accounts" ]]
}

@test "completions/_gh-accounts is valid zsh syntax" {
    if ! command -v zsh >/dev/null 2>&1; then
        skip "zsh is not installed"
    fi
    run zsh -n "${COMPLETION}"
    [[ "${status}" -eq 0 ]]
}

@test "completions/_gh-accounts covers core commands" {
    local cmd
    for cmd in create list update delete test switch set-default agent \
        agent-status agent-load agent-clean agent-reset harden \
        split-mode export backup restore doctor version help \
        merge-configs; do
        grep -q "'${cmd}:" "${COMPLETION}"
    done
}

@test "completions/_gh-accounts covers agent subcommands" {
    local cmd
    for cmd in status load clean reset harden create list run destroy help; do
        grep -q "'${cmd}:" "${COMPLETION}"
    done
}

@test "completions/_gh-accounts covers split-mode actions" {
    grep -q "'enable:" "${COMPLETION}"
    grep -q "'disable:" "${COMPLETION}"
    grep -q "'status:" "${COMPLETION}"
}

@test "completions/_gh-accounts discovers accounts from config and split files" {
    grep -q 'GH_ACCOUNTS_HOME' "${COMPLETION}"
    grep -q '.ssh/config' "${COMPLETION}" || grep -q '/config' "${COMPLETION}"
    grep -q 'gh-accounts' "${COMPLETION}"
    grep -q '\*.conf' "${COMPLETION}"
}

@test "completions/_gh-accounts lists accounts from unified and split configs" {
    if ! command -v zsh >/dev/null 2>&1; then
        skip "zsh is not installed"
    fi

    mkdir -p "${HOME}/.ssh/gh-accounts"
    cat > "${HOME}/.ssh/config" <<'EOF'
# gh-accounts :: work <work@example.com>
Host github-work
    HostName github.com
    User git
    IdentityFile ~/.ssh/github-work
EOF
    cat > "${HOME}/.ssh/gh-accounts/github-personal" <<'EOF'
# gh-accounts :: personal <me@example.com>
Host github-personal
    HostName github.com
EOF
    cat > "${HOME}/.ssh/gh-accounts/lab.conf" <<'EOF'
# extra split file
Host github-lab
    HostName github.com
EOF

    run zsh -c '
        source "'"${COMPLETION}"'"
        _gh_accounts_list_accounts
    '
    [[ "${status}" -eq 0 ]]
    [[ "${output}" == *"work"* ]]
    [[ "${output}" == *"personal"* ]]
    [[ "${output}" == *"lab"* ]]
}

@test "completions/_gh-accounts honors GH_ACCOUNTS_HOME" {
    if ! command -v zsh >/dev/null 2>&1; then
        skip "zsh is not installed"
    fi

    local alt_home="${TEST_HOME}/alt-home"
    mkdir -p "${alt_home}/.ssh"
    cat > "${alt_home}/.ssh/config" <<'EOF'
Host github-fromhome
    HostName github.com
EOF

    run env GH_ACCOUNTS_HOME="${alt_home}" HOME="${TEST_HOME}" zsh -c '
        source "'"${COMPLETION}"'"
        _gh_accounts_list_accounts
    '
    [[ "${status}" -eq 0 ]]
    [[ "${output}" == *"fromhome"* ]]
}

@test "install.sh installs zsh completion and uninstall.sh removes it" {
    run env PREFIX="${TEST_PREFIX}" HOME="${TEST_HOME}" bash "${REPO_ROOT}/install.sh"
    [[ "${status}" -eq 0 ]]
    [[ -f "${TEST_PREFIX}/share/zsh/site-functions/_gh-accounts" ]]
    grep -q '#compdef gh-accounts' "${TEST_PREFIX}/share/zsh/site-functions/_gh-accounts"
    [[ -f "${TEST_PREFIX}/share/gh-accounts/completions/_gh-accounts" ]]

    run env PREFIX="${TEST_PREFIX}" HOME="${TEST_HOME}" bash "${REPO_ROOT}/uninstall.sh"
    [[ "${status}" -eq 0 ]]
    [[ ! -e "${TEST_PREFIX}/share/zsh/site-functions/_gh-accounts" ]]
}

@test "package-release.sh includes completions/_gh-accounts in the unix tarball" {
    if ! command -v zip >/dev/null 2>&1; then
        skip "zip is not installed"
    fi
    run bash "${REPO_ROOT}/scripts/package-release.sh"
    [[ "${status}" -eq 0 ]]
    local version archive
    version="$(tr -d '[:space:]' < "${REPO_ROOT}/VERSION")"
    archive="${REPO_ROOT}/dist/gh-accounts-${version}-unix.tar.gz"
    [[ -f "${archive}" ]]
    tar -tzf "${archive}" | grep -q "gh-accounts-${version}/completions/_gh-accounts"
    rm -rf "${REPO_ROOT}/dist"
}
