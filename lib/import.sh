#!/usr/bin/env bash
# gh-accounts :: import.sh — Import existing SSH keys into gh-accounts management.
# Never moves, copies over, rewrites, or deletes the user's existing key files.
set -euo pipefail

_GH_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=utils.sh
source "${_GH_LIB_DIR}/utils.sh"
# shellcheck source=config.sh
source "${_GH_LIB_DIR}/config.sh"
# shellcheck source=backup.sh
source "${_GH_LIB_DIR}/backup.sh"

IMPORT_USAGE="Usage: gh-accounts import <alias> --key <path> --email <email> [--username <gh_user>] [--json] [--non-interactive]"

# Expand a leading ~ and make the path absolute.
import_resolve_path() {
    local p="${1}"
    # shellcheck disable=SC2088
    case "${p}" in
        "~") p="${HOME}" ;;
        "~/"*) p="${HOME}/${p#\~/}" ;;
    esac
    if [[ "${p}" != /* ]]; then
        p="$(pwd)/${p}"
    fi
    local dir base
    dir="$(dirname "${p}")"
    base="$(basename "${p}")"
    if [[ -d "${dir}" ]]; then
        dir="$(cd "${dir}" && pwd -P)"
    fi
    printf '%s\n' "${dir%/}/${base}"
}

# Render a path for IdentityFile: use ~/ when it lives under HOME.
import_identity_for_config() {
    local p="${1}"
    if [[ "${p}" == "${HOME}/"* ]]; then
        # shellcheck disable=SC2088
        p="~/${p#"${HOME}/"}"
    fi
    if [[ "${p}" == *" "* ]]; then
        printf '"%s"' "${p}"
    else
        printf '%s' "${p}"
    fi
}

# Print candidate private keys in ~/.ssh matching id_* (excluding *.pub).
import_discover_keys() {
    local f
    [[ -d "${GH_SSH_DIR}" ]] || return 0
    for f in "${GH_SSH_DIR}"/id_*; do
        [[ -f "${f}" ]] || continue
        [[ "${f}" == *.pub ]] && continue
        if grep -q "PRIVATE KEY" "${f}" 2>/dev/null; then
            printf '%s\n' "${f}"
        fi
    done
    return 0
}

# Validate that KEY is an existing, readable private key. Never modifies it.
import_validate_key() {
    local key="${1}"
    if [[ ! -e "${key}" ]]; then
        die "Private key not found: ${key}"
    fi
    if [[ ! -f "${key}" ]]; then
        die "Not a regular file: ${key}"
    fi
    if [[ "${key}" == *.pub ]]; then
        die "'${key}' looks like a public key. Pass the private key instead."
    fi
    if [[ ! -r "${key}" ]]; then
        die "Private key is not readable: ${key}"
    fi
    if ! grep -q "PRIVATE KEY" "${key}" 2>/dev/null; then
        die "'${key}' does not look like an SSH private key."
    fi
}

# Warn (never fix) when permissions are too open for OpenSSH.
import_check_permissions() {
    local key="${1}"
    local mode perm group_other
    mode="$(file_mode "${key}" 2>/dev/null || true)"
    [[ -n "${mode}" ]] || return 0
    perm="${mode: -3}"
    group_other="${perm:1:2}"
    if [[ "${group_other}" != "00" ]]; then
        log_warn "Private key ${key} has permissions ${mode}; OpenSSH may refuse it. Consider: chmod 600 ${key}"
    fi
    return 0
}

import_print_pubkey() {
    local key="${1}"
    if [[ -f "${key}.pub" && -r "${key}.pub" ]]; then
        cat "${key}.pub"
        return 0
    fi
    # Derive without writing anything; fails for passphrase-protected keys.
    ssh-keygen -y -P "" -f "${key}" 2>/dev/null || return 1
}

import_write_block() {
    local account="${1}" email="${2}" identity="${3}" username="${4}"
    local alias
    alias="$(host_alias_for "${account}")"
    printf '# gh-accounts :: %s <%s>\n' "${account}" "${email}"
    if [[ -n "${username}" ]]; then
        printf '# gh-accounts-user :: %s <%s>\n' "${account}" "${username}"
    fi
    cat <<EOF
Host ${alias}
    HostName github.com
    User git
    IdentityFile ${identity}
    IdentitiesOnly yes
EOF
}

import_register() {
    local account="${1}" email="${2}" identity="${3}" username="${4}"
    local alias
    alias="$(host_alias_for "${account}")"
    if is_split_mode_enabled; then
        ensure_split_dir
        local split_file="${GH_SPLIT_DIR}/${alias}"
        [[ -f "${split_file}" ]] && die "Split config already exists: ${split_file}"
        import_write_block "${account}" "${email}" "${identity}" "${username}" > "${split_file}"
        chmod 600 "${split_file}"
        log_info "Created split config ${split_file}."
    else
        ensure_ssh_config
        { echo ""; import_write_block "${account}" "${email}" "${identity}" "${username}"; } >> "${GH_SSH_CONFIG}"
        chmod 600 "${GH_SSH_CONFIG}"
        log_info "Added host block for '${account}' to ${GH_SSH_CONFIG}."
    fi
}

import_scan() {
    local json="${1}"
    local keys=()
    local k
    while IFS= read -r k; do
        [[ -n "${k}" ]] && keys+=("${k}")
    done < <(import_discover_keys)

    if [[ "${json}" == "1" ]]; then
        printf '['
        local i readable
        for (( i = 0; i < ${#keys[@]}; i++ )); do
            [[ ${i} -gt 0 ]] && printf ','
            readable=false
            [[ -r "${keys[i]}" ]] && readable=true
            printf '{"path":"%s","readable":%s}' "$(json_escape "${keys[i]}")" "${readable}"
        done
        printf ']\n'
        return 0
    fi

    if [[ ${#keys[@]} -eq 0 ]]; then
        log_info "No existing private keys matching ${GH_SSH_DIR}/id_* were found."
        return 0
    fi
    log_info "Existing private keys found in ${GH_SSH_DIR}:"
    for k in "${keys[@]}"; do
        echo "  - ${k}"
    done
    echo ""
    log_info "Import one with: gh-accounts import <alias> --key <path> --email <email>"
}

# account_import <alias> <key> <email> <username> <json:0|1> <interactive:0|1> <scan:0|1>
account_import() {
    local account="${1}" key="${2}" email="${3}" username="${4}"
    local json="${5}" interactive="${6}" scan="${7}"

    # --scan without --key lists discovered keys (and exits) unless we are in
    # interactive mode with an alias, where discovery becomes a selection prompt.
    if [[ "${scan}" == "1" && -z "${key}" ]]; then
        if [[ "${interactive}" != "1" || -z "${account}" ]]; then
            import_scan "${json}"
            return 0
        fi
    fi

    if [[ -z "${account}" && -z "${key}" && -z "${email}" && "${interactive}" != "1" && "${json}" == "1" ]]; then
        import_scan 1
        return 0
    fi

    if [[ -z "${account}" ]]; then
        if [[ "${interactive}" == "1" ]]; then
            read -r -p "Account alias (e.g. work): " account || true
        else
            die "${IMPORT_USAGE}"
        fi
    fi
    validate_account_name "${account}"

    if account_host_exists "${account}"; then
        die "Host alias already exists for account '${account}'."
    fi
    if account_key_exists "${account}"; then
        die "SSH key already exists for account '${account}': $(key_path_for "${account}")"
    fi

    if [[ -z "${key}" ]]; then
        if [[ "${interactive}" != "1" ]]; then
            die "Missing --key. ${IMPORT_USAGE}"
        fi
        local keys=()
        local k
        while IFS= read -r k; do
            [[ -n "${k}" ]] && keys+=("${k}")
        done < <(import_discover_keys)
        if [[ ${#keys[@]} -eq 0 ]]; then
            die "No existing private keys matching ${GH_SSH_DIR}/id_* were found. Pass --key <path>."
        fi
        echo "Existing private keys:"
        local i
        for (( i = 0; i < ${#keys[@]}; i++ )); do
            printf "  %d) %s\n" "$((i + 1))" "${keys[i]}"
        done
        local choice=""
        read -r -p "Select a key [1-${#keys[@]}] or type a path: " choice || true
        if [[ "${choice}" =~ ^[0-9]+$ ]] && (( choice >= 1 && choice <= ${#keys[@]} )); then
            key="${keys[choice - 1]}"
        elif [[ -n "${choice}" ]]; then
            key="${choice}"
        else
            die "No key selected."
        fi
    fi

    key="$(import_resolve_path "${key}")"
    import_validate_key "${key}"

    if [[ -z "${email}" ]]; then
        if [[ "${interactive}" == "1" ]]; then
            local suggested=""
            if [[ -f "${key}.pub" ]]; then
                suggested="$(awk '{print $NF}' "${key}.pub" 2>/dev/null || true)"
                [[ "${suggested}" == *@*.* ]] || suggested=""
            fi
            if [[ -n "${suggested}" ]]; then
                read -r -p "Email [${suggested}]: " email || true
                [[ -z "${email}" ]] && email="${suggested}"
            else
                read -r -p "Email for this account: " email || true
            fi
        else
            die "Missing --email. ${IMPORT_USAGE}"
        fi
    fi
    validate_email "${email}"

    if [[ -n "${username}" && ! "${username}" =~ ^[a-zA-Z0-9-]+$ ]]; then
        die "Invalid GitHub username '${username}'."
    fi

    local before_sum
    before_sum="$(cksum < "${key}")"

    if [[ "${json}" == "1" ]]; then
        backup_create_auto >&2
    else
        backup_create_auto
    fi

    local identity
    identity="$(import_identity_for_config "${key}")"
    if [[ "${json}" == "1" ]]; then
        import_register "${account}" "${email}" "${identity}" "${username}" >&2
    else
    import_register "${account}" "${email}" "${identity}" "${username}"
    fi

    # Safety net: the imported key must be byte-identical afterwards.
    if [[ "$(cksum < "${key}")" != "${before_sum}" ]]; then
        die "Imported key changed unexpectedly: ${key}"
    fi

    local alias
    alias="$(host_alias_for "${account}")"

    if [[ "${json}" == "1" ]]; then
        printf '{"account":"%s","email":"%s","username":"%s","host_alias":"%s","key_path":"%s","imported":true}\n' \
            "$(json_escape "${account}")" "$(json_escape "${email}")" "$(json_escape "${username}")" \
            "$(json_escape "${alias}")" "$(json_escape "${key}")"
        return 0
    fi

    import_check_permissions "${key}"
    log_success "Imported existing key ${key} as account '${account}' (key left unchanged)."
    echo ""
    local pub
    if pub="$(import_print_pubkey "${key}")" && [[ -n "${pub}" ]]; then
        log_info "Public key (make sure it is added to GitHub → Settings → SSH keys):"
        echo ""
        echo "${pub}"
        echo ""
    fi
    log_info "Git clone usage:"
    echo "  git clone git@${alias}:username/repo.git"
}
