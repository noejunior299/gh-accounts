# Contributing to gh-accounts

Thanks for helping improve **gh-accounts**. This guide matches the workflow in [DEVELOPMENT.md](DEVELOPMENT.md).

## Code of conduct

Be respectful and constructive. Assume good intent, keep discussion focused on the project, and do not post secrets, private keys, or personal SSH configs.

## How to contribute

1. Fork the repository and clone your fork.
2. Create a branch from `main`:

   ```bash
   git checkout -b feature/short-description
   ```

3. Make the change, including tests and docs when behavior changes.
4. Run lint and tests locally (see below).
5. Open a pull request against `main` and fill in the pull request template.

Bug reports and feature ideas belong in GitHub Issues. Use the provided templates.

## Development setup

Requirements:

- Bash 4.3+ (Linux) or a current Bash from Homebrew (macOS)
- OpenSSH (`ssh`, `ssh-keygen`, `ssh-agent`, `ssh-add`)
- [BATS](https://github.com/bats-core/bats-core)
- [ShellCheck](https://www.shellcheck.net/)
- PowerShell 5.1+ if you change the Windows scripts

```bash
git clone https://github.com/noejunior299/gh-accounts.git
cd gh-accounts

# Debian/Ubuntu
sudo apt-get install -y bats shellcheck

# macOS
brew install bash bats-core shellcheck
```

Run the CLI from the source tree:

```bash
bash bin/gh-accounts --help
```

## Lint and test

These are the same commands CI runs:

```bash
make lint    # ShellCheck, using .shellcheckrc
make test    # BATS suite in tests/
make check   # lint + test
```

Equivalent manual commands:

```bash
shellcheck -S warning -x -P SCRIPTDIR -P lib bin/gh-accounts lib/*.sh install.sh uninstall.sh
bats tests/*.bats
```

On Windows, verify PowerShell syntax before opening a PR:

```powershell
$files = @(
  'bin/gh-accounts.ps1',
  'lib/GhAccounts.psm1',
  'lib/GhAccounts.psd1',
  'install.ps1',
  'uninstall.ps1'
)
foreach ($file in $files) {
  $errors = $null
  [void][System.Management.Automation.Language.Parser]::ParseFile((Resolve-Path $file), [ref]$null, [ref]$errors)
  if ($errors) { $errors | ForEach-Object { Write-Error "$file : $_" } }
}
Test-ModuleManifest -Path lib/GhAccounts.psd1
```

CI runs ShellCheck and BATS on Linux and macOS, and PowerShell parsing on Windows.

## Coding guidelines

Follow the style notes in [DEVELOPMENT.md](DEVELOPMENT.md):

- Bash modules live in `lib/` and are sourced by `bin/gh-accounts`
- Windows logic lives in `lib/GhAccounts.psm1` and `bin/gh-accounts.ps1`
- Keep functions small and quote variables
- Validate user input and fail without leaving SSH config half-written
- Never print or log private keys
- Add or update BATS coverage for Bash behavior changes
- Update `README.md` for user-facing commands

## Commit messages

Use conventional prefixes:

- `feat:` new feature
- `fix:` bug fix
- `docs:` documentation
- `test:` tests
- `chore:` maintenance

Example:

```text
feat: add import command for existing SSH keys

Allow users to bring unmanaged keys under gh-accounts.
```

## Pull requests

- Target `main`
- Keep the diff focused
- Describe the problem and the change
- Confirm `make check` passes
- Note any Windows or macOS testing you did
- Link related issues

Maintainers may ask for changes before merge. Please keep the branch up to date with `main`.

## Release process

See [RELEASE.md](RELEASE.md) for tagging, GitHub Releases, and package-manager checklists.
