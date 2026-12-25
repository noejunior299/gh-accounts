# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- Zsh completion (`completions/_gh-accounts`) covering the live CLI surface, nested `agent` and `split-mode` actions, and dynamic account names from `~/.ssh/config` and split-mode files.
- Packaging manifests under `packaging/` for Homebrew, Scoop, AUR, and winget, pinned to the verified `v1.0.0` GitHub Release archives and SHA256 checksums.
- Pure-Bash `json_escape` helper used by `account_export_json` so exported account fields are valid JSON without `jq` or Python.
- Windows `agent` subcommands matching the Unix surface: `status`, `load`, `clean`, `reset`, `harden`, `create`, `list`, `run [--rm]`, `destroy`, and `help`.
- Pester v5 tests for Windows SSH config management, `set-default`, JSON export escaping, and agent worktrees, executed on `windows-latest`.
- `SECURITY.md`, `CODE_OF_CONDUCT.md`, and this changelog.

### Fixed

- Account names are matched literally in SSH config patterns, so `work.prod` no longer collides with lookalikes such as `workXprod`.
- `set-default` preserves a manually written `Host github.com` block and remains idempotent.
- `agent run --rm` always removes the temporary worktree, including when the wrapped command fails, and returns that command's exit code.
- macOS installs use portable `sed` and `stat` helpers instead of GNU-only flags.
- `install.sh` installs agent libraries, shell completions, and the man page; `uninstall.sh` removes them.
- Remote installers pin to the `v1.0.0` GitHub Release and verify downloads against `SHA256SUMS`.
- `awk -v` call sites avoid the gawk reserved name `include`.
- Windows host existence checks, email updates, and JSON export no longer depend on start-of-string regex anchors or double-escaped public keys.

### Changed

- Windows CI runs Pester 5 alongside the existing PowerShell syntax check.
- The Release workflow runs ShellCheck, BATS, PowerShell syntax checks, and Pester before packaging archives, writing `SHA256SUMS`, and publishing the GitHub Release.

## [1.0.0] - 2026-12-25

### Added

- Initial release of gh-accounts for Linux, macOS, and Windows.
- Create, list, update, delete, test, switch, and set-default for GitHub SSH identities.
- Split-mode configs, backup/restore, doctor diagnostics, and JSON export.
- SSH agent helpers (`agent-status`, `agent-load`, `agent-clean`, `agent-reset`, `harden`).
- Per-agent Git worktree isolation (`agent create|list|run|destroy`).
- Installers, uninstallers, bash/fish completions, and a man page.
- CI with ShellCheck, BATS, and PowerShell syntax checks, plus tagged GitHub Releases with checksums.

[Unreleased]: https://github.com/noejunior299/gh-accounts/compare/v1.0.0...HEAD
[1.0.0]: https://github.com/noejunior299/gh-accounts/releases/tag/v1.0.0
