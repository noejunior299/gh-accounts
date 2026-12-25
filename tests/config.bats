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

# ---------------------------------------------------------------------------
# set-default preserves unmanaged Host github.com blocks
# ---------------------------------------------------------------------------
@test "config_set_default preserves a manual Host github.com block" {
    ensure_ssh_config >/dev/null
    ssh-keygen -t ed25519 -C "work@example.com" -f "${GH_SSH_DIR}/github-work" -N "" -q
    cat > "${GH_SSH_CONFIG}" <<'EOF'
Host github.com
    HostName github.com
    User git
    IdentityFile ~/.ssh/manual_github_key
    IdentitiesOnly yes
    # manual default kept by the user

# gh-accounts :: work <work@example.com>
Host github-work
    HostName github.com
    User git
    IdentityFile ~/.ssh/github-work
    IdentitiesOnly yes
EOF

    config_set_default "work" >/dev/null

    grep -qF "IdentityFile ~/.ssh/manual_github_key" "${GH_SSH_CONFIG}"
    grep -qF "# manual default kept by the user" "${GH_SSH_CONFIG}"
    grep -qF "# gh-accounts :: default <work@example.com>" "${GH_SSH_CONFIG}"
    grep -qF "Host github-work" "${GH_SSH_CONFIG}"

    # The unmanaged block must still appear before the managed default.
    local manual_line managed_line
    manual_line="$(grep -nF "IdentityFile ~/.ssh/manual_github_key" "${GH_SSH_CONFIG}" | cut -d: -f1)"
    managed_line="$(grep -nF "# gh-accounts :: default <work@example.com>" "${GH_SSH_CONFIG}" | cut -d: -f1)"
    [[ "${manual_line}" -lt "${managed_line}" ]]
}

@test "config_set_default replaces only the managed default block and is idempotent" {
    ensure_ssh_config >/dev/null
    ssh-keygen -t ed25519 -C "work@example.com" -f "${GH_SSH_DIR}/github-work" -N "" -q
    ssh-keygen -t ed25519 -C "personal@example.com" -f "${GH_SSH_DIR}/github-personal" -N "" -q
    cat > "${GH_SSH_CONFIG}" <<'EOF'
Host github.com
    HostName github.com
    User git
    IdentityFile ~/.ssh/manual_github_key
    IdentitiesOnly yes

# gh-accounts :: work <work@example.com>
Host github-work
    HostName github.com
    User git
    IdentityFile ~/.ssh/github-work
    IdentitiesOnly yes

# gh-accounts :: personal <personal@example.com>
Host github-personal
    HostName github.com
    User git
    IdentityFile ~/.ssh/github-personal
    IdentitiesOnly yes
EOF

    config_set_default "work" >/dev/null
    config_set_default "personal" >/dev/null
    config_set_default "personal" >/dev/null

    grep -qF "IdentityFile ~/.ssh/manual_github_key" "${GH_SSH_CONFIG}"
    grep -qF "# gh-accounts :: default <personal@example.com>" "${GH_SSH_CONFIG}"
    ! grep -qF "# gh-accounts :: default <work@example.com>" "${GH_SSH_CONFIG}"

    local managed_count host_count
    managed_count="$(grep -cF "# gh-accounts :: default " "${GH_SSH_CONFIG}")"
    host_count="$(grep -cxF "Host github.com" "${GH_SSH_CONFIG}")"
    [[ "${managed_count}" -eq 1 ]]
    # One unmanaged Host github.com plus one managed Host github.com.
    [[ "${host_count}" -eq 2 ]]
}
