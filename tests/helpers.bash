# Shared helpers for BATS tests.

# Portable permission bits (GNU stat vs BSD/macOS stat).
file_mode() {
    local path="${1}"
    if stat -c '%a' "${path}" >/dev/null 2>&1; then
        stat -c '%a' "${path}"
    else
        stat -f '%Lp' "${path}"
    fi
}

# Isolate HOME so tests never touch the developer's real ~/.ssh.
isolate_home() {
    TEST_HOME="$(mktemp -d)"
    export TEST_HOME
    export HOME="${TEST_HOME}"
    mkdir -p "${HOME}/.ssh"
    chmod 700 "${HOME}/.ssh"
}
