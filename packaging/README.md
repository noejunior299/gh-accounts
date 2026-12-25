# Packaging manifests

Ready-to-publish manifests for **gh-accounts v1.0.0**. Every URL, checksum, and
install path matches the GitHub Release archives:

| Archive | URL | SHA256 |
|---|---|---|
| Unix tarball | `https://github.com/noejunior299/gh-accounts/releases/download/v1.0.0/gh-accounts-1.0.0-unix.tar.gz` | `8e4cb8f780260e01fe60552cfeb4fc148166eac928e6264325da5e0898329cd4` |
| Windows zip | `https://github.com/noejunior299/gh-accounts/releases/download/v1.0.0/gh-accounts-1.0.0-windows.zip` | `1eff8df1758acb3225103fc08e1b1c52899bc13286b9307ba348b3768404a87b` |

Both archives unpack to a single top-level directory, `gh-accounts-1.0.0/`, with
`bin/`, `lib/`, `completions/`, and `man/` inside it. The v1.0.0 tarball ships
bash and fish completions. Zsh completion (`completions/_gh-accounts`) is
installed by the Homebrew and AUR recipes when that file is present in a later
archive.

## Homebrew tap

Tap repository: [noejunior299/homebrew-tap](https://github.com/noejunior299/homebrew-tap)

1. Copy `packaging/homebrew/gh-accounts.rb` to `Formula/gh-accounts.rb` in the tap.
2. Commit and push the tap.
3. Install and test:

   ```bash
   brew install noejunior299/tap/gh-accounts
   brew test gh-accounts
   brew audit --strict --online noejunior299/tap/gh-accounts
   ```

4. For a later release, bump `url` / `sha256` (and `version` if Homebrew cannot
   infer it from the URL) and push the tap again.

## Scoop bucket

1. Copy `packaging/scoop/gh-accounts.json` into a Scoop bucket, for example
   `bucket/gh-accounts.json`.
2. The manifest sets `extract_dir` to `gh-accounts-1.0.0` so the `bin` shim
   resolves `bin\gh-accounts.ps1` inside the Windows zip.
3. Test:

   ```powershell
   scoop install .\gh-accounts.json
   gh-accounts version
   ```

4. `checkver` / `autoupdate` follow GitHub Releases. After a new tag, run
   `scoop checkver -u` in the bucket (or update `version`, `url`, `hash`, and
   `extract_dir` by hand).

## AUR

1. Copy `packaging/aur/PKGBUILD` and `packaging/aur/.SRCINFO` into a clone of
   `ssh://aur@aur.archlinux.org/gh-accounts.git`.
2. Build in a clean chroot (`extra-x86_64-build` or `makepkg -si`).
3. For a later release, update `pkgver`, `sha256sums`, and regenerate
   `.SRCINFO`:

   ```bash
   updpkgsums
   makepkg --printsrcinfo > .SRCINFO
   git add PKGBUILD .SRCINFO
   git commit -m "gh-accounts X.Y.Z"
   git push
   ```

The recipe installs the binary, Bash libraries, bash/fish completions (and zsh
when present), the man page, and the MIT license.

## winget

1. Fork [microsoft/winget-pkgs](https://github.com/microsoft/winget-pkgs).
2. Copy the three files in `packaging/winget/` to
   `manifests/n/noejunior299/gh-accounts/1.0.0/`.
3. The installer is `InstallerType: zip` with `NestedInstallerType: portable`.
   `RelativeFilePath` is `gh-accounts-1.0.0\bin\gh-accounts.ps1`, matching the
   nested directory inside `gh-accounts-1.0.0-windows.zip`.
   `InstallerSha256` is the uppercase Windows zip digest
   `1EFF8DF1758ACB3225103FC08E1B1C52899BC13286B9307BA348B3768404A87B`.
4. Validate and install locally:

   ```powershell
   winget validate --manifest .\manifests\n\noejunior299\gh-accounts\1.0.0
   winget install --manifest .\manifests\n\noejunior299\gh-accounts\1.0.0
   ```

5. Open a pull request against `microsoft/winget-pkgs`.

## Updating checksums

Download `SHA256SUMS` from the GitHub Release and copy the digest for each
archive into the matching manifest. Never reuse a v1.0.0 hash for a later tag.
