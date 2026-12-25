# Security Policy

## Supported versions

Security fixes are provided for the current release line:

| Version | Supported |
| ------- | --------- |
| 1.0.x   | Yes       |
| < 1.0   | No        |

## Reporting a vulnerability

Please report security issues privately through GitHub Security Advisories for this repository:

https://github.com/noejunior299/gh-accounts/security/advisories/new

Do not open a public issue for undisclosed vulnerabilities, and do not attach private keys, tokens, or personal SSH configs.

Include:

- A description of the issue and its impact
- Steps to reproduce, using a throwaway SSH directory when possible
- Affected versions, operating systems, and whether the Bash or PowerShell CLI is involved
- Any suggested fix, if you have one

You should receive an acknowledgement after the advisory is submitted. We will investigate, prepare a fix, and coordinate disclosure.

## Security scope

`gh-accounts` manages local GitHub SSH identities. Reports in scope include:

- **SSH keys**: generation, storage, permission bits or Windows ACLs, accidental disclosure of private keys, and unsafe key reuse
- **Config permissions**: `~/.ssh`, `~/.ssh/config`, split-mode files, and backup directories; overly permissive modes; unsafe writes that leave config world-readable
- **Release integrity**: GitHub Release archives and `SHA256SUMS`; installers that skip checksum verification or accept a mismatched digest
- Agent isolation, `IdentitiesOnly` hardening, and command injection through account names or config fields

Out of scope:

- Vulnerabilities in OpenSSH, Git, GitHub, or the host operating system
- Social-engineering attacks that require the user to paste a private key
- Issues that require an already-compromised local account with write access to `~/.ssh`

## Safe handling

- Never commit private keys, `~/.ssh/config` from a real machine, or backup archives
- Prefer isolated `HOME` / `GH_ACCOUNTS_HOME` directories when reproducing bugs
- Verify release downloads with `SHA256SUMS` before installing
