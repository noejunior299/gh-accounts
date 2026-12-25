# Packaging manifests

Ready-to-publish manifests for **gh-accounts v1.1.0**. Every URL, checksum, and
install path matches the GitHub Release archives:

| Archive | URL | SHA256 |
|---|---|---|
| Unix tarball | `https://github.com/noejunior299/gh-accounts/releases/download/v1.1.0/gh-accounts-1.1.0-unix.tar.gz` | `ecf53f3c9b3fe578b737c40fede7dec854c29c317242c83de26b50785290c418` |
| Windows zip | `https://github.com/noejunior299/gh-accounts/releases/download/v1.1.0/gh-accounts-1.1.0-windows.zip` | `de0dd7628e7d7e71f0655a7c959380e50d745b356072684423c64142b050d62c` |

Both archives unpack to a single top-level directory, `gh-accounts-1.1.0/`, with
`bin/`, `lib/`, `completions/`, and `man/` inside it. The v1.1.0 tarball ships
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
2. The manifest sets `extract_dir` to `gh-accounts-1.1.0` so the `bin` shim
   resolves `bin\gh-accounts.exe` inside the Windows zip.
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
   `manifests/n/noejunior299/gh-accounts/1.1.0/`.
3. The installer is `InstallerType: zip` with `NestedInstallerType: portable`.
   `RelativeFilePath` is `gh-accounts-1.1.0\bin\gh-accounts.exe`, matching the
   nested directory inside `gh-accounts-1.1.0-windows.zip`.
   `InstallerSha256` is the uppercase Windows zip digest
   `DE0DD7628E7D7E71F0655A7C959380E50D745B356072684423C64142B050D62C`.
4. Validate and install locally:

   ```powershell
   winget validate --manifest .\manifests\n\noejunior299\gh-accounts\1.1.0
   winget install --manifest .\manifests\n\noejunior299\gh-accounts\1.1.0
   ```

5. Open a pull request against `microsoft/winget-pkgs`.

## Updating checksums

Download `SHA256SUMS` from the GitHub Release and copy the digest for each
archive into the matching manifest. Never reuse a v1.1.0 hash for a later tag.
