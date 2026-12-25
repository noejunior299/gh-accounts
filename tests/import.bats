#!/usr/bin/env bats
# =============================================================================
# gh-accounts :: import.bats
# Tests for importing existing SSH keys without modifying them.
# =============================================================================

setup() {
    load helpers
    isolate_home
    CLI="${BATS_TEST_DIRNAME}/../bin/gh-accounts"
    ssh-keygen -t ed25519 -N "" -C "me@example.com" -f "${HOME}/.ssh/id_ed25519" -q
    cp "${HOME}/.ssh/id_ed25519" "${HOME}/key-before"
    chmod 600 "${HOME}/.ssh/id_ed25519"
}

teardown() {
    [[ -n "${TEST_HOME:-}" && -d "${TEST_HOME}" ]] && rm -rf "${TEST_HOME}"
}

@test "import registers an existing key non-interactively" {
    run "${CLI}" import work --key "${HOME}/.ssh/id_ed25519" --username octocat --email me@example.com --non-interactive
    [[ "${status}" -eq 0 ]]
    grep -qxF "Host github-work" "${HOME}/.ssh/config"
    grep -q "IdentityFile ~/.ssh/id_ed25519" "${HOME}/.ssh/config"
    grep -q "# gh-accounts :: work <me@example.com>" "${HOME}/.ssh/config"
    grep -q "# gh-accounts-user :: work <octocat>" "${HOME}/.ssh/config"
    cmp "${HOME}/key-before" "${HOME}/.ssh/id_ed25519"
    [[ ! -e "${HOME}/.ssh/github-work" ]]
}

@test "import accepts a tilde path" {
    run "${CLI}" import personal --key "~/.ssh/id_ed25519" --email me@example.com --non-interactive
    [[ "${status}" -eq 0 ]]
    grep -qxF "Host github-personal" "${HOME}/.ssh/config"
    cmp "${HOME}/key-before" "${HOME}/.ssh/id_ed25519"
}

@test "import fails when the private key is missing" {
    run "${CLI}" import work --key "${HOME}/.ssh/missing" --email me@example.com --non-interactive
    [[ "${status}" -ne 0 ]]
    [[ "${output}" == *"Private key not found"* ]]
    [[ ! -f "${HOME}/.ssh/config" ]] || ! grep -q "github-work" "${HOME}/.ssh/config"
}

@test "import rejects a duplicate alias" {
    run "${CLI}" import work --key "${HOME}/.ssh/id_ed25519" --email me@example.com --non-interactive
    [[ "${status}" -eq 0 ]]
    run "${CLI}" import work --key "${HOME}/.ssh/id_ed25519" --email other@example.com --non-interactive
    [[ "${status}" -ne 0 ]]
    [[ "${output}" == *"already exists"* ]]
    [[ "$(grep -c "^Host github-work$" "${HOME}/.ssh/config")" -eq 1 ]]
    cmp "${HOME}/key-before" "${HOME}/.ssh/id_ed25519"
}

@test "import --json prints a JSON object and no banner" {
    run "${CLI}" import work --key "${HOME}/.ssh/id_ed25519" --username octocat --email me@example.com --json --non-interactive
    [[ "${status}" -eq 0 ]]
    [[ "${output}" == *'{"account":"work"'* ]]
    [[ "${output}" == *'"imported":true'* ]]
    [[ "${output}" == *'"username":"octocat"'* ]]
    json_line="$(printf '%s\n' "${output}" | tail -n 1)"
    python3 -c 'import json,sys; json.loads(sys.argv[1])' "${json_line}"
}

@test "import --scan --json lists existing id_* private keys" {
    run "${CLI}" import --scan --json
    [[ "${status}" -eq 0 ]]
    [[ "${output}" == *"id_ed25519"* ]]
    python3 -c 'import json,sys; data=json.loads(sys.argv[1]); assert isinstance(data, list) and data' "${output}"
}

@test "import without required flags fails when non-interactive" {
    run "${CLI}" import work --non-interactive
    [[ "${status}" -ne 0 ]]
    [[ "${output}" == *"Missing --key"* ]]
}

@test "import works in split mode" {
    "${CLI}" split-mode enable >/dev/null
    run "${CLI}" import work --key "${HOME}/.ssh/id_ed25519" --email me@example.com --non-interactive
    [[ "${status}" -eq 0 ]]
    [[ -f "${HOME}/.ssh/gh-accounts/github-work" ]]
    grep -q "IdentityFile ~/.ssh/id_ed25519" "${HOME}/.ssh/gh-accounts/github-work"
    cmp "${HOME}/key-before" "${HOME}/.ssh/id_ed25519"
}

@test "delete of an imported account leaves the existing key in place" {
    "${CLI}" import work --key "${HOME}/.ssh/id_ed25519" --email me@example.com --non-interactive >/dev/null
    run bash -c "printf 'y\n' | '${CLI}' delete work"

    [[ -f "${HOME}/.ssh/id_ed25519" ]]
    cmp "${HOME}/key-before" "${HOME}/.ssh/id_ed25519"
    ! grep -q "Host github-work" "${HOME}/.ssh/config"
}

@test "import rejects a public key path" {
    run "${CLI}" import work --key "${HOME}/.ssh/id_ed25519.pub" --email me@example.com --non-interactive
    [[ "${status}" -ne 0 ]]
    [[ "${output}" == *"public key"* ]]
}
