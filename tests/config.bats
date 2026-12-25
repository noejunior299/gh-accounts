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

# ---------------------------------------------------------------------------
# Literal matching for account names with regex metacharacters
# ---------------------------------------------------------------------------
@test "config_remove_unified does not delete a similarly named account when the target contains a dot" {
    ensure_ssh_config >/dev/null
    config_add_unified "workXprod" "x@example.com" >/dev/null
    config_add_unified "work.prod" "dot@example.com" >/dev/null

    config_remove_unified "work.prod" >/dev/null

    grep -qF "# gh-accounts :: workXprod " "${GH_SSH_CONFIG}"
    grep -qF "Host github-workXprod" "${GH_SSH_CONFIG}"
    ! grep -qF "# gh-accounts :: work.prod " "${GH_SSH_CONFIG}"
    ! grep -qF "Host github-work.prod" "${GH_SSH_CONFIG}"
}

@test "config_update_email_unified updates only the exact dotted account name" {
    ensure_ssh_config >/dev/null
    config_add_unified "workXprod" "x@example.com" >/dev/null
    config_add_unified "work.prod" "dot@example.com" >/dev/null

    config_update_email_unified "work.prod" "newdot@example.com" >/dev/null

    grep -qF "# gh-accounts :: work.prod <newdot@example.com>" "${GH_SSH_CONFIG}"
    grep -qF "# gh-accounts :: workXprod <x@example.com>" "${GH_SSH_CONFIG}"
}

@test "config_list_accounts distinguishes work.prod from workXprod" {
    ensure_ssh_config >/dev/null
    config_add_unified "workXprod" "x@example.com" >/dev/null
    config_add_unified "work.prod" "dot@example.com" >/dev/null

    local listed
    listed="$(config_list_accounts)"
    echo "${listed}" | grep -q '^work.prod|'
    echo "${listed}" | grep -q '^workXprod|'
}

@test "removing work.prod leaves workXprod when work.prod was never added" {
    ensure_ssh_config >/dev/null
    config_add_unified "workXprod" "x@example.com" >/dev/null

    config_remove_unified "work.prod" >/dev/null

    grep -qF "# gh-accounts :: workXprod " "${GH_SSH_CONFIG}"
    grep -qF "Host github-workXprod" "${GH_SSH_CONFIG}"
}
