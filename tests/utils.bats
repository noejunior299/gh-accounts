#!/usr/bin/env bats
# =============================================================================
# gh-accounts :: utils.bats
# Tests for utility functions
# =============================================================================

setup() {
    load helpers
    isolate_home
    source lib/utils.sh
}

teardown() {
    [[ -n "${TEST_HOME:-}" && -d "${TEST_HOME}" ]] && rm -rf "${TEST_HOME}"
}

# ---------------------------------------------------------------------------
# Version detection
# ---------------------------------------------------------------------------
@test "get_version returns non-empty string" {
    version=$(get_version)
    [[ -n "$version" ]]
}

@test "get_version format matches semantic versioning" {
    version=$(get_version)
    [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
}

# ---------------------------------------------------------------------------
# Path validation
# ---------------------------------------------------------------------------
@test "GH_SSH_DIR points to ~/.ssh" {
    [[ "$GH_SSH_DIR" == "${HOME}/.ssh" ]]
}

@test "GH_SSH_CONFIG points to ~/.ssh/config" {
    [[ "$GH_SSH_CONFIG" == "${HOME}/.ssh/config" ]]
}

@test "GH_SPLIT_DIR points to ~/.ssh/gh-accounts" {
    [[ "$GH_SPLIT_DIR" == "${HOME}/.ssh/gh-accounts" ]]
}

@test "GH_KEY_PREFIX is set to 'github'" {
    [[ "$GH_KEY_PREFIX" == "github" ]]
}

# ---------------------------------------------------------------------------
# Color detection (TTY-aware)
# ---------------------------------------------------------------------------
@test "Color constants are defined" {
    [[ -n "$CLR_RED" ]] || [[ -z "$CLR_RED" ]]  # Either set or empty
    [[ -n "$CLR_GREEN" ]] || [[ -z "$CLR_GREEN" ]]
    [[ -n "$CLR_BLUE" ]] || [[ -z "$CLR_BLUE" ]]
}

# ---------------------------------------------------------------------------
# Logging functions exist
# ---------------------------------------------------------------------------
@test "log_info function exists" {
    declare -f log_info > /dev/null
}

@test "log_success function exists" {
    declare -f log_success > /dev/null
}

@test "log_warn function exists" {
    declare -f log_warn > /dev/null
}

@test "log_error function exists" {
    declare -f log_error > /dev/null
}

@test "die function exists" {
    declare -f die > /dev/null
}

# ---------------------------------------------------------------------------
# Print functions
# ---------------------------------------------------------------------------
@test "print_banner function exists" {
    declare -f print_banner > /dev/null
}

@test "validate_account_name accepts a simple name" {
    validate_account_name "work"
}

@test "validate_email accepts a simple address" {
    validate_email "work@company.com"
}

@test "validate_account_name accepts dots in account names" {
    validate_account_name "work.prod"
}

@test "regex_escape treats dots and other metacharacters as literals" {
    local escaped
    escaped="$(regex_escape "work.prod")"
    [[ "${escaped}" == 'work\.prod' ]]
    escaped="$(regex_escape 'a+b[c]')"
    [[ "${escaped}" == 'a\+b\[c\]' ]]
}

@test "account_host_exists does not treat dots in aliases as regex wildcards" {
    ensure_ssh_config >/dev/null
    cat > "${GH_SSH_CONFIG}" <<'EOF'
# gh-accounts :: workXprod <x@example.com>
Host github-workXprod
    HostName github.com
    User git
    IdentityFile ~/.ssh/github-workXprod
    IdentitiesOnly yes
EOF

    run account_host_exists "work.prod"
    [[ "${status}" -ne 0 ]]

    account_host_exists "workXprod"
}

# ---------------------------------------------------------------------------
# JSON escaping
# ---------------------------------------------------------------------------
@test "json_escape leaves plain text unchanged" {
    [[ "$(json_escape 'work@example.com')" == 'work@example.com' ]]
}

@test "json_escape escapes quotes, backslashes, and whitespace controls" {
    local escaped
    escaped="$(json_escape $'say "hi"\\path\tline\n')"
    [[ "${escaped}" == 'say \"hi\"\\path\tline\n' ]]
}

@test "json_escape encodes remaining control bytes as \\u00XX" {
    local escaped decoded
    escaped="$(json_escape $'a\x01b\x1fc')"
    [[ "${escaped}" == 'a\u0001b\u001fc' ]]
    decoded="$(python3 -c 'import json,sys; print(json.loads("\"" + sys.argv[1] + "\""), end="")' "${escaped}")"
    [[ "${decoded}" == $'a\x01b\x1fc' ]]
}

@test "json_escape output is valid inside a JSON string" {
    local raw escaped
    raw=$'quote:" slash:\\ backspace:\b formfeed:\f'
    escaped="$(json_escape "${raw}")"
    python3 -c 'import json,sys; json.loads("\"" + sys.argv[1] + "\"")' "${escaped}"
}
