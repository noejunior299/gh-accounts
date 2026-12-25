#!/usr/bin/env bash
# =============================================================================
# gh-accounts :: utils.sh
# Shared utility functions: colors, logging, validation, permissions.
# =============================================================================

set -euo pipefail

# Allow libraries and tests to source this module more than once.
if [[ -n "${_GH_ACCOUNTS_UTILS_LOADED:-}" ]]; then
    return 0
fi
_GH_ACCOUNTS_UTILS_LOADED=1

# ---------------------------------------------------------------------------
# Directory & file constants
# ---------------------------------------------------------------------------
readonly GH_SSH_DIR="${HOME}/.ssh"
readonly GH_SSH_CONFIG="${GH_SSH_DIR}/config"
readonly GH_SPLIT_DIR="${GH_SSH_DIR}/gh-accounts"
readonly GH_BACKUP_DIR="${GH_SSH_DIR}/gh-accounts-backups"
readonly GH_KEY_PREFIX="github"

# ---------------------------------------------------------------------------
# ANSI color helpers (safe for piped / non-tty output)
# ---------------------------------------------------------------------------
if [[ -t 1 ]]; then
    readonly CLR_RED='\033[0;31m'
    readonly CLR_GREEN='\033[0;32m'
    readonly CLR_YELLOW='\033[0;33m'
    readonly CLR_BLUE='\033[0;34m'
    readonly CLR_CYAN='\033[0;36m'
    readonly CLR_BOLD='\033[1m'
    readonly CLR_RESET='\033[0m'
else
    readonly CLR_RED=''
    readonly CLR_GREEN=''
    readonly CLR_YELLOW=''
    readonly CLR_BLUE=''
    readonly CLR_CYAN=''
    readonly CLR_BOLD=''
    readonly CLR_RESET=''
fi

# ---------------------------------------------------------------------------
# Logging
# ---------------------------------------------------------------------------
log_info()    { echo -e "${CLR_BLUE}[info]${CLR_RESET}    $*"; }
log_success() { echo -e "${CLR_GREEN}[success]${CLR_RESET} $*"; }
log_warn()    { echo -e "${CLR_YELLOW}[warn]${CLR_RESET}    $*"; }
log_error()   { echo -e "${CLR_RED}[error]${CLR_RESET}   $*" >&2; }

die() {
    log_error "$@"
    exit 1
}

# ---------------------------------------------------------------------------
# ASCII banner
# ---------------------------------------------------------------------------
print_banner() {
    echo -e "${CLR_CYAN}"
    cat << 'EOF'
        __                               __         
  ___ _/ /  ___ _______ ___  __ _____   / /____
 / _ `/ _ \/ _ `/ __/ __/ _ \/ // / _ \/ __(_-<
 \_, /_//_/\_,_/\__/\__/\___/\_,_/_//_/\__/___/
/___/
EOF
    echo -e "${CLR_RESET}"
    v=$(get_version)
    echo -e "  ${CLR_BOLD}GitHub SSH Account Manager${CLR_RESET}  ·  v${v}"
    echo ""
}

# ---------------------------------------------------------------------------
# Version
# ---------------------------------------------------------------------------
get_version() {
    local version_file
    # Resolve from installed location or source tree
    for version_file in \
        "/usr/local/share/gh-accounts/VERSION" \
        "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/VERSION"; do
        if [[ -f "${version_file}" ]]; then
            tr -d '[:space:]' < "${version_file}"
            return 0
        fi
    done
    echo "unknown"
}

# ---------------------------------------------------------------------------
# Input validation
# ---------------------------------------------------------------------------
validate_account_name() {
    local name="${1:-}"
    if [[ -z "${name}" ]]; then
        die "Account name is required."
    fi
    if [[ ! "${name}" =~ ^[a-zA-Z0-9._-]+$ ]]; then
        die "Invalid account name '${name}'. Use only alphanumerics, dots, hyphens, and underscores."
    fi
}

validate_email() {
    local email="${1:-}"
    if [[ -z "${email}" ]]; then
        die "Email address is required."
    fi
    if [[ ! "${email}" =~ ^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$ ]]; then
        die "Invalid email address '${email}'."
    fi
}

# Escape a string so it can be interpolated into a POSIX regex as a literal.
# Account names may contain '.' (and historically other regex metacharacters),
# which must never be treated as wildcards when matching SSH config blocks.
regex_escape() {
    local s="${1-}"
    local out=""
    local c
    local i
    for (( i = 0; i < ${#s}; i++ )); do
        c="${s:i:1}"
        case "${c}" in
            '\'|'.'|'['|']'|'^'|'$'|'*'|'+'|'?'|'('|')'|'{'|'}'|'|')
                out+="\\${c}"
                ;;
            *)
                out+="${c}"
                ;;
        esac
    done
    printf '%s' "${out}"
}

# ---------------------------------------------------------------------------
# Portable filesystem helpers (GNU coreutils and BSD/macOS)
# ---------------------------------------------------------------------------

# Print octal permission bits for a path (e.g. 700, 600).
# Tries GNU `stat -c '%a'` first, then BSD/macOS `stat -f '%Lp'`.
# Returns non-zero if the mode cannot be read.
file_mode() {
    local path="${1:-}"
    local mode=""

    [[ -n "${path}" ]] || return 1

    if mode="$(stat -c '%a' "${path}" 2>/dev/null)" && [[ "${mode}" =~ ^[0-7]{3,4}$ ]]; then
        printf '%s\n' "${mode}"
        return 0
    fi

    if mode="$(stat -f '%Lp' "${path}" 2>/dev/null)" && [[ "${mode}" =~ ^[0-7]{3,4}$ ]]; then
        printf '%s\n' "${mode}"
        return 0
    fi

    return 1
}

# Apply a sed script to a file in place without GNU `sed -i`.
# BSD/macOS `sed -i` requires a backup suffix; using `-i -e ...` can create
# stray files named with a `-e` suffix. This helper writes a temp file and
# replaces the original while preserving permission bits.
# Usage: sed_inplace <file> [sed args...]
sed_inplace() {
    local file="${1:-}"
    shift || return 1

    [[ -n "${file}" && -f "${file}" ]] || return 1
    [[ $# -gt 0 ]] || return 1

    local tmp mode
    tmp="$(mktemp "${TMPDIR:-/tmp}/gh-accounts-sed.XXXXXX")" || return 1

    if ! sed "$@" "${file}" > "${tmp}"; then
        rm -f "${tmp}"
        return 1
    fi

    mode="$(file_mode "${file}" 2>/dev/null || true)"
    mv "${tmp}" "${file}"
    if [[ -n "${mode}" ]]; then
        chmod "${mode}" "${file}"
    fi
}

# Drop trailing blank lines from a file in place, preserving permissions.
trim_trailing_blank_lines() {
    local file="${1:-}"
    [[ -n "${file}" && -f "${file}" ]] || return 1

    local tmp mode
    tmp="$(mktemp "${TMPDIR:-/tmp}/gh-accounts-trim.XXXXXX")" || return 1

    awk '
        { lines[NR] = $0 }
        END {
            last = NR
            while (last > 0 && lines[last] == "") last--
            for (i = 1; i <= last; i++) print lines[i]
        }
    ' "${file}" > "${tmp}"

    mode="$(file_mode "${file}" 2>/dev/null || true)"
    mv "${tmp}" "${file}"
    if [[ -n "${mode}" ]]; then
        chmod "${mode}" "${file}"
    fi
}

# ---------------------------------------------------------------------------
# SSH directory & permissions
# ---------------------------------------------------------------------------
ensure_ssh_dir() {
    if [[ ! -d "${GH_SSH_DIR}" ]]; then
        mkdir -p "${GH_SSH_DIR}"
        log_info "Created ${GH_SSH_DIR}"
    fi
    chmod 700 "${GH_SSH_DIR}"
}

ensure_split_dir() {
    if [[ ! -d "${GH_SPLIT_DIR}" ]]; then
        mkdir -p "${GH_SPLIT_DIR}"
        log_info "Created ${GH_SPLIT_DIR}"
    fi
    chmod 700 "${GH_SPLIT_DIR}"
}

ensure_backup_dir() {
    if [[ ! -d "${GH_BACKUP_DIR}" ]]; then
        mkdir -p "${GH_BACKUP_DIR}"
        log_info "Created ${GH_BACKUP_DIR}"
    fi
    chmod 700 "${GH_BACKUP_DIR}"
}

set_key_permissions() {
    local key_path="${1}"
    if [[ -f "${key_path}" ]]; then
        chmod 600 "${key_path}"
    fi
    if [[ -f "${key_path}.pub" ]]; then
        chmod 644 "${key_path}.pub"
    fi
}

# ---------------------------------------------------------------------------
# SSH config touch helper (creates if missing)
# ---------------------------------------------------------------------------
ensure_ssh_config() {
    ensure_ssh_dir
    if [[ ! -f "${GH_SSH_CONFIG}" ]]; then
        touch "${GH_SSH_CONFIG}"
        chmod 600 "${GH_SSH_CONFIG}"
        log_info "Created ${GH_SSH_CONFIG}"
    fi
}

# ---------------------------------------------------------------------------
# Key path helpers
# ---------------------------------------------------------------------------
key_path_for() {
    local account="${1}"
    echo "${GH_SSH_DIR}/${GH_KEY_PREFIX}-${account}"
}

host_alias_for() {
    local account="${1}"
    echo "github-${account}"
}

# ---------------------------------------------------------------------------
# Account existence checks
# ---------------------------------------------------------------------------
account_key_exists() {
    local account="${1}"
    local kp
    kp="$(key_path_for "${account}")"
    [[ -f "${kp}" ]]
}

account_host_exists() {
    local account="${1}"
    local alias
    alias="$(host_alias_for "${account}")"
    # Check unified config with a literal whole-line match so aliases such as
    # github-work.prod never match github-workXprod.
    if [[ -f "${GH_SSH_CONFIG}" ]] && grep -qxF "Host ${alias}" "${GH_SSH_CONFIG}" 2>/dev/null; then
        return 0
    fi
    # Check split config
    if [[ -f "${GH_SPLIT_DIR}/${alias}" ]]; then
        return 0
    fi
    return 1
}

# ---------------------------------------------------------------------------
# ssh-agent helpers
# ---------------------------------------------------------------------------
ensure_ssh_agent() {
    if ! ssh-add -l &>/dev/null; then
        if [[ -z "${SSH_AUTH_SOCK:-}" ]]; then
            output=$(ssh-agent -s) || return 1
            eval "${output}" >/dev/null 2>&1
            log_info "Started ssh-agent (PID ${SSH_AGENT_PID:-unknown})."
        fi
    fi
}

# ---------------------------------------------------------------------------
# Split-mode detection
# ---------------------------------------------------------------------------
is_split_mode_enabled() {
    if [[ -f "${GH_SSH_CONFIG}" ]] && grep -qF "Include ${GH_SPLIT_DIR}/*" "${GH_SSH_CONFIG}" 2>/dev/null; then
        return 0
    fi
    return 1
}

# ---------------------------------------------------------------------------
# Extract email from a public key file comment (3rd field)
# Falls back to gh-accounts comment marker if present, else "unknown"
# ---------------------------------------------------------------------------
email_from_pubkey() {
    local key_path="${1}"
    local pub_file="${key_path}.pub"
    if [[ -f "${pub_file}" ]]; then
        local comment
        comment="$(awk '{print $NF}' "${pub_file}" 2>/dev/null)"
        if [[ -n "${comment}" ]]; then
            echo "${comment}"
            return 0
        fi
    fi
    echo "unknown"
}

# ---------------------------------------------------------------------------
# Confirm prompt
# ---------------------------------------------------------------------------
confirm() {
    local prompt="${1:-Are you sure?}"
    local answer
    echo -en "${CLR_YELLOW}${prompt} [y/N]: ${CLR_RESET}"
    read -r answer
    [[ "${answer}" =~ ^[Yy]$ ]]
}

# ---------------------------------------------------------------------------
# JSON string escaping (pure Bash; no jq/python required)
# Escapes \, ", and control characters for inclusion in a JSON string value.
# Bytes 0x00-0x1F become the short forms \b \f \n \r \t or \u00XX.
# UTF-8 bytes (>= 0x80) are emitted unchanged.
# ---------------------------------------------------------------------------
json_escape() {
    local input="${1-}"
    local output=""
    local i char code
    local LC_ALL=C

    for (( i = 0; i < ${#input}; i++ )); do
        char="${input:i:1}"
        case "${char}" in
            '"')  output+='\"' ;;
            $'\\') output+='\\' ;;
            $'\b') output+='\b' ;;
            $'\f') output+='\f' ;;
            $'\n') output+='\n' ;;
            $'\r') output+='\r' ;;
            $'\t') output+='\t' ;;
            *)
                printf -v code '%d' "'${char}"
                if (( code < 0 )); then
                    code=$((code + 256))
                fi
                if (( code < 32 )); then
                    printf -v char '\\u%04x' "${code}"
                    output+="${char}"
                else
                    output+="${char}"
                fi
                ;;
        esac
    done

    printf '%s' "${output}"
}
