#!/usr/bin/env bash
# gh-accounts :: config.sh — SSH config management (unified + split mode)
set -euo pipefail

_GH_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=utils.sh
source "${_GH_LIB_DIR}/utils.sh"

build_host_block() {
    local account="${1}" email="${2}"
    local alias kp
    alias="$(host_alias_for "${account}")"
    kp="$(key_path_for "${account}")"
    cat <<EOF
# gh-accounts :: ${account} <${email}>
Host ${alias}
    HostName github.com
    User git
    IdentityFile ${kp}
    IdentitiesOnly yes
EOF
}

config_add_unified() {
    local account="${1}" email="${2}"
    ensure_ssh_config
    { echo ""; build_host_block "${account}" "${email}"; } >> "${GH_SSH_CONFIG}"
    chmod 600 "${GH_SSH_CONFIG}"
    log_info "Added host block for '${account}' to ${GH_SSH_CONFIG}."
}

config_add_split() {
    local account="${1}" email="${2}"
    ensure_split_dir
    local alias split_file
    alias="$(host_alias_for "${account}")"
    split_file="${GH_SPLIT_DIR}/${alias}"
    [[ -f "${split_file}" ]] && die "Split config already exists: ${split_file}"
    build_host_block "${account}" "${email}" > "${split_file}"
    chmod 600 "${split_file}"
    log_info "Created split config ${split_file}."
}

# True when FILE contains a managed marker for ACCOUNT (literal prefix match).
config_has_account_marker() {
    local account="${1}" file="${2}"
    local prefix="# gh-accounts :: ${account} "
    [[ -f "${file}" ]] || return 1
    awk -v prefix="${prefix}" '
        index($0, prefix) == 1 { found = 1; exit }
        END { exit found ? 0 : 1 }
    ' "${file}"
}

config_remove_unified() {
    local account="${1}"
    [[ ! -f "${GH_SSH_CONFIG}" ]] && return 0
    local tmp_file prefix skip=0
    tmp_file="$(mktemp)"
    prefix="# gh-accounts :: ${account} "
    while IFS= read -r line || [[ -n "${line}" ]]; do
        if [[ "${skip}" -eq 0 && "${line}" == "${prefix}"* ]]; then
            skip=1
            continue
        fi
        if [[ "${skip}" -eq 1 ]]; then
            [[ -z "${line}" ]] && skip=0
            continue
        fi
        printf '%s\n' "${line}" >> "${tmp_file}"
    done < "${GH_SSH_CONFIG}"
    trim_trailing_blank_lines "${tmp_file}" || true
    mv "${tmp_file}" "${GH_SSH_CONFIG}"
    chmod 600 "${GH_SSH_CONFIG}"
    log_info "Removed host block for '${account}' from ${GH_SSH_CONFIG}."
}

config_remove_split() {
    local account="${1}" alias split_file
    alias="$(host_alias_for "${account}")"
    split_file="${GH_SPLIT_DIR}/${alias}"
    [[ -f "${split_file}" ]] && rm -f "${split_file}" && log_info "Removed split config ${split_file}."
}

# Rewrite managed marker lines for ACCOUNT to NEW_EMAIL using a literal prefix.
_config_rewrite_account_email() {
    local account="${1}" new_email="${2}" file="${3}"
    local tmp_file prefix replacement
    tmp_file="$(mktemp)"
    prefix="# gh-accounts :: ${account} "
    replacement="# gh-accounts :: ${account} <${new_email}>"
    awk -v prefix="${prefix}" -v replacement="${replacement}" '
        index($0, prefix) == 1 { print replacement; next }
        { print }
    ' "${file}" > "${tmp_file}"
    mv "${tmp_file}" "${file}"
}

config_update_email_unified() {
    local account="${1}" new_email="${2}"
    [[ ! -f "${GH_SSH_CONFIG}" ]] && die "SSH config not found: ${GH_SSH_CONFIG}"
    config_has_account_marker "${account}" "${GH_SSH_CONFIG}" || return 1
    _config_rewrite_account_email "${account}" "${new_email}" "${GH_SSH_CONFIG}"
    chmod 600 "${GH_SSH_CONFIG}"
    log_info "Updated email for '${account}' in unified config."
}

config_update_email_split() {
    local account="${1}" new_email="${2}" alias split_file
    alias="$(host_alias_for "${account}")"
    split_file="${GH_SPLIT_DIR}/${alias}"
    [[ ! -f "${split_file}" ]] && return 1
    _config_rewrite_account_email "${account}" "${new_email}" "${split_file}"
    chmod 600 "${split_file}"
    log_info "Updated email for '${account}' in split config."
}

# Parse Host blocks from a single config file.
# Detects any Host entry whose HostName is github.com.
# Output per entry: account|email|alias|key_path|mode|managed
# "managed" is "yes" if the block has a gh-accounts comment, "no" otherwise.
_config_parse_file() {
    local file="${1}" mode="${2}"
    [[ -f "${file}" ]] || return 0
    local current_alias="" current_identity="" current_hostname="" is_managed="no" managed_email=""

    while IFS= read -r line || [[ -n "${line}" ]]; do
        if [[ "${line}" =~ ^#\ gh-accounts\ ::\ ([^\ ]+)\ \<([^>]+)\> ]]; then
            managed_email="${BASH_REMATCH[2]}"; is_managed="yes"; continue
        fi
        if [[ "${line}" =~ ^Host\ +(.+)$ ]]; then
            local new_alias="${BASH_REMATCH[1]}"
            _config_flush_block "${current_alias}" "${current_identity}" "${current_hostname}" "${mode}" "${is_managed}" "${managed_email}"
            current_alias="${new_alias}"
            current_identity="" current_hostname="" is_managed="no" managed_email=""
            continue
        fi
        if [[ -n "${current_alias}" ]]; then
            [[ "${line}" =~ ^[[:space:]]+HostName[[:space:]]+(.+)$ ]] && current_hostname="${BASH_REMATCH[1]}"
            [[ "${line}" =~ ^[[:space:]]+IdentityFile[[:space:]]+(.+)$ ]] && current_identity="${BASH_REMATCH[1]}"
        fi
    done < "${file}"
    _config_flush_block "${current_alias}" "${current_identity}" "${current_hostname}" "${mode}" "${is_managed}" "${managed_email}"
}

_config_flush_block() {
    local alias="${1}" identity="${2}" hostname="${3}" mode="${4}" is_managed="${5}" managed_email="${6}"
    [[ "${hostname}" == "github.com" ]] || return 0
    [[ -n "${alias}" ]] || return 0
    local acct
    if [[ "${alias}" == "github.com" ]]; then acct="default"
    elif [[ "${alias}" =~ ^github-(.+)$ ]]; then acct="${BASH_REMATCH[1]:-${alias}}"
    else acct="${alias}"; fi
    local key_path="${identity/#\~/${HOME}}"
    local email
    if [[ -n "${managed_email}" ]]; then email="${managed_email}"
    else email="$(email_from_pubkey "${key_path}")"; fi
    echo "${acct}|${email}|${alias}|${key_path}|${mode}|${is_managed}"
}

# List all GitHub SSH accounts. Output: account|email|alias|key_path|mode|managed
config_list_accounts() {
    local found=0
    local seen_aliases=""

    # 1. Parse unified config
    if [[ -f "${GH_SSH_CONFIG}" ]]; then
        local results
        results="$(_config_parse_file "${GH_SSH_CONFIG}" "unified")" || true
        if [[ -n "${results}" ]]; then
            echo "${results}"
            # Track aliases to avoid duplicates from split
            while IFS='|' read -r _ _ a _ _ _; do
                seen_aliases="${seen_aliases}|${a}|"
            done <<< "${results}"
            found=1
        fi
    fi

    # 2. Parse split config files
    if [[ -d "${GH_SPLIT_DIR}" ]]; then
        for split_file in "${GH_SPLIT_DIR}"/github-*; do
            [[ -f "${split_file}" ]] || continue
            local results
            results="$(_config_parse_file "${split_file}" "split")" || true
            if [[ -n "${results}" ]]; then
                while IFS='|' read -r acct email alias kp mode managed; do
                    # Skip if already seen in unified config
                    if [[ "${seen_aliases}" == *"|${alias}|"* ]]; then
                        continue
                    fi
                    echo "${acct}|${email}|${alias}|${kp}|${mode}|${managed}"
                    found=1
                done <<< "${results}"
            fi
        done
    fi

    return $(( found == 0 ))
}

# Enable split mode: add Include directive to top of main config
config_enable_split_mode() {
    ensure_ssh_config
    ensure_split_dir
    local include_line="Include ${GH_SPLIT_DIR}/*"
    if grep -qF "${include_line}" "${GH_SSH_CONFIG}" 2>/dev/null; then
        log_warn "Split mode is already enabled."
        return 0
    fi
    local tmp_file
    tmp_file="$(mktemp)"
    { echo "${include_line}"; echo ""; cat "${GH_SSH_CONFIG}"; } > "${tmp_file}"
    mv "${tmp_file}" "${GH_SSH_CONFIG}"
    chmod 600 "${GH_SSH_CONFIG}"
    log_success "Split mode enabled. Include directive added to ${GH_SSH_CONFIG}."
}

# Disable split mode: remove Include directive from main config
config_disable_split_mode() {
    [[ ! -f "${GH_SSH_CONFIG}" ]] && { log_warn "No SSH config found."; return 0; }
    local include_line="Include ${GH_SPLIT_DIR}/*"
    grep -qF "${include_line}" "${GH_SSH_CONFIG}" 2>/dev/null || { log_warn "Split mode is not enabled."; return 0; }
    local tmp_include
    tmp_include="$(mktemp)"
    awk -v target="${include_line}" '$0 != target { print }' "${GH_SSH_CONFIG}" > "${tmp_include}"
    mv "${tmp_include}" "${GH_SSH_CONFIG}"
    sed_inplace "${GH_SSH_CONFIG}" '/./,$!d'
    chmod 600 "${GH_SSH_CONFIG}"
    log_success "Split mode disabled. Include directive removed from ${GH_SSH_CONFIG}."
}

# Merge all split configs into unified config
config_merge_all() {
    [[ ! -d "${GH_SPLIT_DIR}" ]] && { log_warn "No split config directory found."; return 0; }
    local count=0
    for split_file in "${GH_SPLIT_DIR}"/github-*; do
        [[ -f "${split_file}" ]] || continue
        echo "" >> "${GH_SSH_CONFIG}"
        cat "${split_file}" >> "${GH_SSH_CONFIG}"
        rm -f "${split_file}"
        count=$((count + 1))
    done
    if [[ ${count} -eq 0 ]]; then
        log_warn "No split config files found to merge."
        return 0
    fi
    chmod 600 "${GH_SSH_CONFIG}"
    log_success "Merged ${count} split config(s) into ${GH_SSH_CONFIG}."
    config_disable_split_mode
}

# Split gh-accounts blocks from unified config into per-account files
config_split_all() {
    [[ ! -f "${GH_SSH_CONFIG}" ]] && die "No SSH config found: ${GH_SSH_CONFIG}"
    ensure_split_dir
    local count=0 current_account="" current_block="" in_block=0
    while IFS= read -r line; do
        if [[ "${line}" =~ ^#\ gh-accounts\ ::\ ([^\ ]+) ]]; then
            if [[ -n "${current_account}" ]]; then
                _config_write_split_block "${current_account}" "${current_block}"
                count=$((count + 1))
            fi
            current_account="${BASH_REMATCH[1]}"
            current_block="${line}"
            in_block=1
        elif [[ ${in_block} -eq 1 ]]; then
            if [[ -z "${line}" ]]; then
                _config_write_split_block "${current_account}" "${current_block}"
                count=$((count + 1))
                current_account="" current_block="" in_block=0
            else
                current_block="${current_block}
${line}"
            fi
        fi
    done < "${GH_SSH_CONFIG}"
    if [[ -n "${current_account}" ]]; then
        _config_write_split_block "${current_account}" "${current_block}"
        count=$((count + 1))
    fi
    [[ ${count} -eq 0 ]] && { log_warn "No gh-accounts blocks found in unified config."; return 0; }
    # Remove blocks from unified config
    local tmp_file skip=0
    tmp_file="$(mktemp)"
    while IFS= read -r line; do
        if [[ "${line}" =~ ^#\ gh-accounts\ :: ]]; then skip=1; continue; fi
        if [[ ${skip} -eq 1 ]]; then
            [[ -z "${line}" ]] && { skip=0; continue; }
            continue
        fi
        echo "${line}" >> "${tmp_file}"
    done < "${GH_SSH_CONFIG}"
    mv "${tmp_file}" "${GH_SSH_CONFIG}"
    chmod 600 "${GH_SSH_CONFIG}"
    config_enable_split_mode
    log_success "Split ${count} account(s) into ${GH_SPLIT_DIR}/."
}

# Internal: write a single block to a split config file
_config_write_split_block() {
    local account="${1}" block="${2}"
    local alias
    alias="$(host_alias_for "${account}")"
    echo "${block}" > "${GH_SPLIT_DIR}/${alias}"
    chmod 600 "${GH_SPLIT_DIR}/${alias}"
}

# Collect all host aliases managed by gh-accounts (for duplicate detection)
config_get_all_aliases() {
    local aliases=()
    if [[ -f "${GH_SSH_CONFIG}" ]]; then
        while IFS= read -r line; do
            [[ "${line}" =~ ^Host\ (github-[a-zA-Z0-9._-]+)$ ]] && aliases+=("${BASH_REMATCH[1]}")
        done < "${GH_SSH_CONFIG}"
    fi
    if [[ -d "${GH_SPLIT_DIR}" ]]; then
        for f in "${GH_SPLIT_DIR}"/github-*; do
            [[ -f "${f}" ]] || continue
            aliases+=("$(basename "${f}")")
        done
    fi
    printf '%s\n' "${aliases[@]}" | sort -u
}

# Set a default account for SSH (Host github.com without prefix)
config_set_default() {
    local account="${1}"
    local key_path
    key_path="$(config_get_key_path "${account}")"
    [[ ! -f "${key_path}" ]] && die "Key not found for account '${account}': ${key_path}"

    # Check if split mode is enabled
    if [[ -f "${GH_SSH_CONFIG}" ]] && grep -qF "Include ${GH_SPLIT_DIR}/*" "${GH_SSH_CONFIG}"; then
        die "Cannot set default account in split mode. Run 'gh-accounts merge-configs' first."
    fi

    ensure_ssh_config

    # Remove only the gh-accounts-managed default block. A manually written
    # "Host github.com" stanza without the managed marker must be preserved.
    if [[ -f "${GH_SSH_CONFIG}" ]]; then
        local tmp_file
        tmp_file="$(mktemp)"
        local skip=0
        local managed_default_prefix="# gh-accounts :: default "
        while IFS= read -r line || [[ -n "${line}" ]]; do
            if [[ "${skip}" -eq 0 && "${line}" == "${managed_default_prefix}"* ]]; then
                skip=1
                continue
            fi
            if [[ ${skip} -eq 1 ]]; then
                if [[ -z "${line}" ]]; then
                    skip=0
                    continue
                fi
                if [[ "${line}" == "Host github.com" || "${line}" =~ ^[[:space:]] ]]; then
                    continue
                fi
                skip=0
            fi
            printf '%s\n' "${line}" >> "${tmp_file}"
        done < "${GH_SSH_CONFIG}"
        mv "${tmp_file}" "${GH_SSH_CONFIG}"
    fi

    # Add the new default Host block
    local email
    email="$(email_from_pubkey "${key_path}")"
    { echo ""; cat <<EOF
# gh-accounts :: default <${email}>
Host github.com
    HostName github.com
    User git
    IdentityFile ${key_path}
    IdentitiesOnly yes
EOF
    } >> "${GH_SSH_CONFIG}"
    chmod 600 "${GH_SSH_CONFIG}"
    log_success "Set '${account}' as the default SSH account for github.com."
}

# Return the IdentityFile configured for ACCOUNT (expanded), falling back to the
# conventional ~/.ssh/github-<account> path. Lets imported keys that live at a
# custom path (e.g. ~/.ssh/id_ed25519) be found by agent and default commands.
config_get_key_path() {
    local account="${1}"
    local accounts
    accounts="$(config_list_accounts 2>/dev/null)" || true
    local acct _email alias kp _mode _managed
    while IFS='|' read -r acct _email alias kp _mode _managed; do
        if [[ "${acct}" == "${account}" && -n "${kp}" && "${alias}" != "github.com" ]]; then
            printf '%s\n' "${kp}"
            return 0
        fi
    done <<< "${accounts}"
    key_path_for "${account}"
}
