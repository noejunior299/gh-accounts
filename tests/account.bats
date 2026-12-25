#!/usr/bin/env bats
# =============================================================================
# gh-accounts :: account.bats
# Tests for account CRUD operations
# =============================================================================

setup() {
    load helpers
    isolate_home
    source lib/utils.sh
    source lib/config.sh
    source lib/backup.sh
    source lib/account.sh
}

teardown() {
    [[ -n "${TEST_HOME:-}" && -d "${TEST_HOME}" ]] && rm -rf "${TEST_HOME}"
}

# ---------------------------------------------------------------------------
# Account functions exist
# ---------------------------------------------------------------------------
@test "account_create function exists" {
    declare -f account_create > /dev/null
}

@test "account_list function exists" {
    declare -f account_list > /dev/null
}

@test "account_delete function exists" {
    declare -f account_delete > /dev/null
}

@test "account_update function exists" {
    declare -f account_update > /dev/null
}

@test "account_test function exists" {
    declare -f account_test > /dev/null
}

@test "account_switch function exists" {
    declare -f account_switch > /dev/null
}

@test "account_set_default function exists" {
    declare -f account_set_default > /dev/null
}

@test "account_export_json function exists" {
    declare -f account_export_json > /dev/null
}

# ---------------------------------------------------------------------------
# Key pair generation
# ---------------------------------------------------------------------------
@test "generated key uses ed25519 algorithm" {
    grep -q "ssh-keygen -t ed25519" "$BATS_TEST_DIRNAME/../lib/account.sh"
}

@test "key generation sets correct permissions (600)" {
    grep -q "chmod 600" "$BATS_TEST_DIRNAME/../lib/utils.sh"
    grep -q "set_key_permissions" "$BATS_TEST_DIRNAME/../lib/account.sh"
}
