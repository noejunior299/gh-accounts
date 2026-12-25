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

# ---------------------------------------------------------------------------
# Account names containing regex metacharacters
# ---------------------------------------------------------------------------
@test "dotted account names survive add, list, get, set-default, and remove" {
    account_create "workXprod" "x@example.com" >/dev/null
    account_create "work.prod" "dot@example.com" >/dev/null

    account_key_exists "work.prod"
    account_key_exists "workXprod"
    account_host_exists "work.prod"
    account_host_exists "workXprod"

    local listed
    listed="$(config_list_accounts)"
    echo "${listed}" | grep -q '^work.prod|'
    echo "${listed}" | grep -q '^workXprod|'

    run account_list
    [[ "${status}" -eq 0 ]]
    echo "${output}" | grep -q 'work.prod'
    echo "${output}" | grep -q 'workXprod'

    account_set_default "work.prod" >/dev/null
    grep -qF "IdentityFile ${HOME}/.ssh/github-work.prod" "${GH_SSH_CONFIG}"
    grep -qF "# gh-accounts :: workXprod " "${GH_SSH_CONFIG}"
    grep -qF "Host github-workXprod" "${GH_SSH_CONFIG}"

    # Remove only the dotted account; the lookalike name must remain intact.
    config_remove_unified "work.prod" >/dev/null
    rm -f "$(key_path_for "work.prod")" "$(key_path_for "work.prod").pub"

    ! account_key_exists "work.prod"
    ! account_host_exists "work.prod"
    account_key_exists "workXprod"
    account_host_exists "workXprod"
    grep -qF "# gh-accounts :: workXprod " "${GH_SSH_CONFIG}"
    ! grep -qF "# gh-accounts :: work.prod " "${GH_SSH_CONFIG}"
}

# ---------------------------------------------------------------------------
# JSON export escaping
# ---------------------------------------------------------------------------
@test "account_export_json returns an empty array when no accounts exist" {
    run account_export_json
    [[ "${status}" -eq 0 ]]
    [[ "${output}" == "[]" ]]
    python3 -c 'import json,sys; json.loads(sys.argv[1])' "${output}"
}

@test "account_export_json escapes quotes, backslashes, and special characters" {
    account_create "work" "work@example.com" >/dev/null

    # Inject JSON-sensitive characters into exported string fields.
    local weird_email='dev+"ops"\team@example.com'
    local kp tmp
    kp="$(key_path_for "work")"
    tmp="$(mktemp)"
    while IFS= read -r line || [[ -n "${line}" ]]; do
        if [[ "${line}" == "# gh-accounts :: work <"* ]]; then
            printf '%s\n' "# gh-accounts :: work <${weird_email}>"
        else
            printf '%s\n' "${line}"
        fi
    done < "${GH_SSH_CONFIG}" > "${tmp}"
    mv "${tmp}" "${GH_SSH_CONFIG}"
    printf 'ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFakeKeyMaterial %s\n' "${weird_email}" > "${kp}.pub"

    local exported
    exported="$(account_export_json)"

    python3 - "${exported}" "${weird_email}" <<'PY'
import json, sys
payload = json.loads(sys.argv[1])
assert isinstance(payload, list) and len(payload) == 1
entry = payload[0]
assert entry["account"] == "work"
assert entry["email"] == sys.argv[2]
assert '"' in entry["email"]
assert "\\" in entry["email"]
assert '"' in entry["public_key"]
assert "\\" in entry["public_key"]
assert entry["key_exists"] is True
PY
}

@test "account_export_json emits valid JSON for ordinary account fields" {
    account_create "personal" "me@example.com" >/dev/null
    local exported
    exported="$(account_export_json)"
    python3 -c 'import json,sys; data=json.loads(sys.argv[1]); assert data[0]["account"]=="personal"' "${exported}"
}
