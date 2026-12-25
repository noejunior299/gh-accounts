#!/usr/bin/env bats
# =============================================================================
# gh-accounts :: agent-worktree.bats
# Tests for per-agent Git worktree isolation
# =============================================================================

setup() {
    load helpers
    isolate_home
    source lib/utils.sh
    source lib/config.sh
    source lib/account.sh
    source lib/agent-worktree.sh
}

teardown() {
    [[ -n "${TEST_HOME:-}" && -d "${TEST_HOME}" ]] && rm -rf "${TEST_HOME}"
}

# ---------------------------------------------------------------------------
# Worktree functions exist
# ---------------------------------------------------------------------------
@test "agent_worktree_create function exists" {
    declare -f agent_worktree_create > /dev/null
}

@test "agent_worktree_list function exists" {
    declare -f agent_worktree_list > /dev/null
}

@test "agent_worktree_run function exists" {
    declare -f agent_worktree_run > /dev/null
}

@test "agent_worktree_destroy function exists" {
    declare -f agent_worktree_destroy > /dev/null
}

# ---------------------------------------------------------------------------
# Naming convention & isolation primitives
# ---------------------------------------------------------------------------
@test "worktree path uses ../<repo>--<agent> convention" {
    local p
    p="$(agent_worktree_path /tmp/opencode/repo agentX)"
    [[ "${p}" == "/tmp/opencode/repo--agentX" ]]
}

@test "resolve_repo fails outside a git repository" {
    run agent_worktree_resolve_repo /tmp
    [[ "${status}" -ne 0 ]]
}

@test "per-worktree identity isolation uses --worktree config" {
    grep -q "config --worktree user.name" "$BATS_TEST_DIRNAME/../lib/agent-worktree.sh"
    grep -q "config --worktree user.email" "$BATS_TEST_DIRNAME/../lib/agent-worktree.sh"
}

@test "create enables per-worktree config extension" {
    grep -q "extensions.worktreeConfig true" "$BATS_TEST_DIRNAME/../lib/agent-worktree.sh"
}

# ---------------------------------------------------------------------------
# agent run --rm cleanup
# ---------------------------------------------------------------------------
_setup_agent_repo() {
    AGENT_REPO="${TEST_HOME}/repo"
    mkdir -p "${AGENT_REPO}"
    git -C "${AGENT_REPO}" init -q
    git -C "${AGENT_REPO}" config user.email "agent@example.com"
    git -C "${AGENT_REPO}" config user.name "agent"
    echo "init" > "${AGENT_REPO}/README"
    git -C "${AGENT_REPO}" add README
    git -C "${AGENT_REPO}" commit -q -m "init"
}

@test "agent run --rm removes the worktree after a successful command" {
    _setup_agent_repo
    agent_worktree_create "runner" "${AGENT_REPO}" >/dev/null
    local wt
    wt="$(agent_worktree_path "${AGENT_REPO}" "runner")"
    [[ -d "${wt}" ]]

    run agent_worktree_run "runner" "${AGENT_REPO}" --rm -- bash -c 'exit 0'
    [[ "${status}" -eq 0 ]]
    [[ ! -d "${wt}" ]]
}

@test "agent run --rm removes the worktree when the command exits 42 and returns 42" {
    _setup_agent_repo
    agent_worktree_create "runner" "${AGENT_REPO}" >/dev/null
    local wt
    wt="$(agent_worktree_path "${AGENT_REPO}" "runner")"
    [[ -d "${wt}" ]]

    # Invoke through a set -e wrapper so a failing command cannot skip cleanup.
    run bash -c '
        set -euo pipefail
        cd "'"${BATS_TEST_DIRNAME}/.."'"
        source lib/utils.sh
        source lib/config.sh
        source lib/agent-worktree.sh
        agent_worktree_run runner "'"${AGENT_REPO}"'" --rm -- bash -c "exit 42"
    '
    [[ "${status}" -eq 42 ]]
    [[ ! -d "${wt}" ]]
    ! git -C "${AGENT_REPO}" worktree list --porcelain | grep -qF "${wt}"
}