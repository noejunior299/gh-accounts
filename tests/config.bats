#!/usr/bin/env bats
# =============================================================================
# gh-accounts :: config.bats
# Tests for SSH config read/write functionality
# =============================================================================

setup() {
    load helpers
    isolate_home
    source lib/utils.sh
    source lib/config.sh
}

teardown() {
    [[ -n "${TEST_HOME:-}" && -d "${TEST_HOME}" ]] && rm -rf "${TEST_HOME}"
}

# ---------------------------------------------------------------------------
# Config file creation and existence
# ---------------------------------------------------------------------------
@test "ensure_ssh_dir creates ~/.ssh if missing" {
    rm -rf "${GH_SSH_DIR}"

    ensure_ssh_dir >/dev/null

    [[ -d "${GH_SSH_DIR}" ]]
    [[ "$(file_mode "${GH_SSH_DIR}")" == "700" ]]
}

@test "ensure_ssh_dir sets correct permissions on ~/.ssh" {
    chmod 755 "${GH_SSH_DIR}"
    ensure_ssh_dir >/dev/null

    [[ "$(file_mode "${GH_SSH_DIR}")" == "700" ]]
}

@test "ensure_ssh_config creates config when missing" {
    rm -f "${GH_SSH_CONFIG}"
    ensure_ssh_config >/dev/null

    [[ -f "${GH_SSH_CONFIG}" ]]
    [[ "$(file_mode "${GH_SSH_CONFIG}")" == "600" ]]
}

@test "config_list_accounts returns empty when no GitHub hosts exist" {
    ensure_ssh_config >/dev/null
    run config_list_accounts
    [[ "${status}" -ne 0 || -z "${output}" ]]
}

# ---------------------------------------------------------------------------
# Split mode operations
# ---------------------------------------------------------------------------
@test "is_split_mode_enabled returns false when split dir missing" {
    ensure_ssh_config >/dev/null
    ! is_split_mode_enabled
}

@test "split mode functions exist" {
    declare -f config_enable_split_mode > /dev/null
    declare -f config_disable_split_mode > /dev/null
    declare -f config_merge_all > /dev/null
}
