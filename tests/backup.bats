#!/usr/bin/env bats
# =============================================================================
# gh-accounts :: backup.bats
# Tests for backup and restore functionality
# =============================================================================

setup() {
    load helpers
    isolate_home
    source lib/utils.sh
    source lib/backup.sh
}

teardown() {
    [[ -n "${TEST_HOME:-}" && -d "${TEST_HOME}" ]] && rm -rf "${TEST_HOME}"
}

# ---------------------------------------------------------------------------
# Backup functions exist
# ---------------------------------------------------------------------------
@test "backup_create function exists" {
    declare -f backup_create > /dev/null
}

@test "backup_restore function exists" {
    declare -f backup_restore > /dev/null
}

@test "backup directory constant is set" {
    [[ -n "$GH_BACKUP_DIR" ]]
}

# ---------------------------------------------------------------------------
# Backup file generation
# ---------------------------------------------------------------------------
@test "backup stores files in a timestamped directory" {
    grep -q 'mkdir -p "${backup_path}"' "$BATS_TEST_DIRNAME/../lib/backup.sh"
}

@test "backup includes timestamp in filename" {
    grep -q "date\|strftime" "$BATS_TEST_DIRNAME/../lib/backup.sh"
}

@test "backup_create copies an existing SSH config" {
    printf 'Host example\n' > "${GH_SSH_CONFIG}"
    chmod 600 "${GH_SSH_CONFIG}"

    backup_create >/dev/null

    local found=0
    local dir
    for dir in "${GH_BACKUP_DIR}"/*/; do
        [[ -f "${dir}/config" ]] && found=1
    done
    [[ "${found}" -eq 1 ]]
}
