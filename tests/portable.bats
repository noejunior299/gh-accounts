#!/usr/bin/env bats
# =============================================================================
# gh-accounts :: portable.bats
# Regression tests for GNU/BSD portable helpers and permission checks
# =============================================================================

setup() {
    load helpers
    isolate_home
    source lib/utils.sh
    source lib/config.sh
    source lib/doctor.sh
}

teardown() {
    [[ -n "${TEST_HOME:-}" && -d "${TEST_HOME}" ]] && rm -rf "${TEST_HOME}"
}

# ---------------------------------------------------------------------------
# file_mode
# ---------------------------------------------------------------------------
@test "file_mode reports directory permissions" {
    chmod 700 "${GH_SSH_DIR}"
    [[ "$(file_mode "${GH_SSH_DIR}")" == "700" ]]
}

@test "file_mode reports file permissions" {
    local sample="${TEST_HOME}/mode-sample"
    printf 'secret\n' > "${sample}"
    chmod 600 "${sample}"
    [[ "$(file_mode "${sample}")" == "600" ]]

    chmod 644 "${sample}"
    [[ "$(file_mode "${sample}")" == "644" ]]
}

@test "file_mode fails for a missing path" {
    run file_mode "${TEST_HOME}/does-not-exist"
    [[ "${status}" -ne 0 ]]
}

@test "file_mode matches the platform stat implementation" {
    local sample="${TEST_HOME}/mode-match"
    printf 'data\n' > "${sample}"
    chmod 640 "${sample}"

    local expected
    if expected="$(stat -c '%a' "${sample}" 2>/dev/null)" && [[ "${expected}" =~ ^[0-7]{3,4}$ ]]; then
        :
    else
        expected="$(stat -f '%Lp' "${sample}")"
    fi

    [[ "$(file_mode "${sample}")" == "${expected}" ]]
}

# ---------------------------------------------------------------------------
# sed_inplace
# ---------------------------------------------------------------------------
@test "sed_inplace edits a file and preserves permissions" {
    local sample="${TEST_HOME}/edit-me"
    printf 'hello world\n' > "${sample}"
    chmod 600 "${sample}"

    sed_inplace "${sample}" 's/world/gh-accounts/'

    [[ "$(cat "${sample}")" == "hello gh-accounts" ]]
    [[ "$(file_mode "${sample}")" == "600" ]]
}

@test "sed_inplace does not leave backup or -e sidecar files" {
    local sample="${TEST_HOME}/no-sidecar"
    printf 'alpha\n' > "${sample}"
    chmod 644 "${sample}"

    sed_inplace "${sample}" -e 's/alpha/beta/'

    [[ "$(cat "${sample}")" == "beta" ]]
    [[ ! -e "${sample}-e" ]]
    [[ ! -e "${sample}-e.bak" ]]
    [[ ! -e "${sample}.bak" ]]
    # No leftover temp files next to the target
    run bash -c "ls -1 '${TEST_HOME}' | grep -E 'no-sidecar.+|gh-accounts-sed'"
    [[ "${status}" -ne 0 ]]
}

@test "sed_inplace returns non-zero when the file is missing" {
    run sed_inplace "${TEST_HOME}/missing" 's/a/b/'
    [[ "${status}" -ne 0 ]]
}

@test "trim_trailing_blank_lines removes only trailing empty lines" {
    local sample="${TEST_HOME}/trim-me"
    printf 'keep\n\ninside\n\n\n' > "${sample}"
    chmod 600 "${sample}"

    trim_trailing_blank_lines "${sample}"

    [[ "$(cat "${sample}")" == $'keep\n\ninside' ]]
    [[ "$(file_mode "${sample}")" == "600" ]]
}

# ---------------------------------------------------------------------------
# config operations that previously used GNU sed -i
# ---------------------------------------------------------------------------
@test "config_update_email_unified rewrites the managed comment" {
    ensure_ssh_config >/dev/null
    config_add_unified "work" "old@example.com" >/dev/null

    config_update_email_unified "work" "new@example.com" >/dev/null

    grep -q '^# gh-accounts :: work <new@example.com>$' "${GH_SSH_CONFIG}"
    ! grep -q 'old@example.com' "${GH_SSH_CONFIG}"
    [[ "$(file_mode "${GH_SSH_CONFIG}")" == "600" ]]
}

@test "config_update_email_split rewrites the split config comment" {
    config_add_split "work" "old@example.com" >/dev/null
    local split_file="${GH_SPLIT_DIR}/github-work"

    config_update_email_split "work" "new@example.com" >/dev/null

    grep -q '^# gh-accounts :: work <new@example.com>$' "${split_file}"
    [[ "$(file_mode "${split_file}")" == "600" ]]
}

@test "config_disable_split_mode removes the Include directive" {
    ensure_ssh_config >/dev/null
    printf 'Host example\n    HostName example.com\n' > "${GH_SSH_CONFIG}"
    chmod 600 "${GH_SSH_CONFIG}"
    config_enable_split_mode >/dev/null

    config_disable_split_mode >/dev/null

    ! grep -qF "Include ${GH_SPLIT_DIR}/*" "${GH_SSH_CONFIG}"
    grep -q '^Host example$' "${GH_SSH_CONFIG}"
    [[ "$(file_mode "${GH_SSH_CONFIG}")" == "600" ]]
}

@test "config_remove_unified deletes the managed block" {
    ensure_ssh_config >/dev/null
    printf 'Host keep\n    HostName keep.example\n' > "${GH_SSH_CONFIG}"
    chmod 600 "${GH_SSH_CONFIG}"
    config_add_unified "work" "work@example.com" >/dev/null

    config_remove_unified "work" >/dev/null

    ! grep -q 'github-work' "${GH_SSH_CONFIG}"
    grep -q '^Host keep$' "${GH_SSH_CONFIG}"
}

# ---------------------------------------------------------------------------
# doctor permission checks
# ---------------------------------------------------------------------------
@test "doctor_check_permissions accepts 700 ~/.ssh and 600 config" {
    ensure_ssh_config >/dev/null
    chmod 700 "${GH_SSH_DIR}"
    chmod 600 "${GH_SSH_CONFIG}"

    run doctor_check_permissions
    [[ "${status}" -eq 0 ]]
    [[ "${output}" == *"700"* ]]
    [[ "${output}" == *"600"* ]]
    [[ "${output}" != *"expected 700"* ]]
    [[ "${output}" != *"expected 600"* ]]
}

@test "doctor_check_permissions warns when ~/.ssh is not 700" {
    ensure_ssh_dir >/dev/null
    chmod 755 "${GH_SSH_DIR}"

    run doctor_check_permissions
    [[ "${status}" -eq 0 ]]
    [[ "${output}" == *"755"* ]]
    [[ "${output}" == *"expected 700"* ]]
}

@test "doctor_check_keys reports a key whose mode is not 600" {
    ensure_ssh_config >/dev/null
    config_add_unified "work" "work@example.com" >/dev/null
    local kp
    kp="$(key_path_for "work")"
    printf 'fake-key\n' > "${kp}"
    printf 'ssh-ed25519 AAAA work@example.com\n' > "${kp}.pub"
    chmod 644 "${kp}"

    run doctor_check_keys
    [[ "${status}" -eq 0 ]]
    [[ "${output}" == *"permissions 644"* ]]
    [[ "${output}" == *"expected 600"* ]]
}

@test "config and doctor call sites avoid GNU-only sed -i and stat -c" {
    ! grep -nE '^[[:space:]]*sed -i' "${BATS_TEST_DIRNAME}/../lib/config.sh"
    ! grep -nE 'stat -c' "${BATS_TEST_DIRNAME}/../lib/doctor.sh"
    ! grep -nE '^[[:space:]]*sed -i' "${BATS_TEST_DIRNAME}/../lib/"*.sh
}
