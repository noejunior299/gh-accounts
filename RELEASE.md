# Release and distribution checklist

Use this checklist when cutting a `gh-accounts` release and publishing it to package managers.

## 1. Prepare the version

1. Confirm `main` is green in GitHub Actions (`CI` workflow).
2. Update the version in every place that stores it:
   - `VERSION`
   - `lib/GhAccounts.psd1` (`ModuleVersion`)
   - `man/gh-accounts.1` (the `.TH` header)
3. Move finished items in the `README.md` roadmap if the release includes them.
4. Run the local checks:

   ```bash
   make check
   bash scripts/package-release.sh
   ```

5. Commit the version bump:

   ```bash
   git add VERSION lib/GhAccounts.psd1 man/gh-accounts.1 README.md
   git commit -m "chore: bump version to X.Y.Z"
   git push origin main
   ```

## 2. Tag and publish the GitHub Release

The `Release` workflow runs on tags matching `v*`. The tag **must** match `VERSION` (`v1.1.0` for `1.1.0`).

```bash
git checkout main
git pull origin main
git tag -a "vX.Y.Z" -m "gh-accounts X.Y.Z"
git push origin "vX.Y.Z"
```

The workflow then:

1. Checks that the tag matches `VERSION`
2. Builds `gh-accounts-X.Y.Z-unix.tar.gz` and `gh-accounts-X.Y.Z-windows.zip`
3. Writes `SHA256SUMS`
4. Creates the GitHub Release and attaches those files

After the workflow finishes:

- [ ] Release page exists at `https://github.com/noejunior299/gh-accounts/releases/tag/vX.Y.Z`
- [ ] Unix tarball, Windows zip, and `SHA256SUMS` are attached
- [ ] Checksums match a local download:

  ```bash
  sha256sum -c SHA256SUMS
  ```

- [ ] Fresh install from the archive works on Linux or macOS:

  ```bash
  tar -xzf gh-accounts-X.Y.Z-unix.tar.gz
  cd gh-accounts-X.Y.Z
  sudo bash install.sh
  gh-accounts version
  ```

## 3. Homebrew tap / formula

Homebrew is the usual macOS (and Linuxbrew) path.

1. Create or update a tap repository, for example `noejunior299/homebrew-tap`.
2. Add `Formula/gh-accounts.rb` that points at the Unix tarball from the GitHub Release.
3. Fill in the SHA256 from `SHA256SUMS`.
4. Formula sketch:

   ```ruby
   class GhAccounts < Formula
     desc "Manage multiple GitHub SSH identities"
     homepage "https://github.com/noejunior299/gh-accounts"
     url "https://github.com/noejunior299/gh-accounts/releases/download/vX.Y.Z/gh-accounts-X.Y.Z-unix.tar.gz"
     sha256 "REPLACE_WITH_UNIX_TARBALL_SHA256"
     license "MIT"

     def install
       bin.install "bin/gh-accounts"
       (share/"gh-accounts").install "lib", "VERSION", "LICENSE"
       bash_completion.install "completions/gh-accounts.bash" => "gh-accounts"
       fish_completion.install "completions/gh-accounts.fish"
       man1.install "man/gh-accounts.1"
     end

     test do
       assert_match "gh-accounts v#{version}", shell_output("#{bin}/gh-accounts version")
     end
   end
   ```

5. Verify:

   ```bash
   brew install noejunior299/tap/gh-accounts
   brew test gh-accounts
   brew audit --strict gh-accounts
   ```

6. Document install in the README once the tap is public:

   ```bash
   brew install noejunior299/tap/gh-accounts
   ```

## 4. AUR

1. Create or update the AUR package (`gh-accounts` or `gh-accounts-bin`).
2. Point `source` at the Unix tarball for the new tag.
3. Set `sha256sums` from `SHA256SUMS`.
4. Minimal `PKGBUILD` sketch:

   ```bash
   pkgname=gh-accounts
   pkgver=X.Y.Z
   pkgrel=1
   pkgdesc="Manage multiple GitHub SSH identities"
   arch=('any')
   url="https://github.com/noejunior299/gh-accounts"
   license=('MIT')
   depends=('bash' 'openssh')
   source=("${pkgname}-${pkgver}.tar.gz::https://github.com/noejunior299/gh-accounts/releases/download/v${pkgver}/gh-accounts-${pkgver}-unix.tar.gz")
   sha256sums=('REPLACE_WITH_UNIX_TARBALL_SHA256')

   package() {
     cd "gh-accounts-${pkgver}"
     install -Dm755 bin/gh-accounts "${pkgdir}/usr/bin/gh-accounts"
     install -dm755 "${pkgdir}/usr/share/gh-accounts"
     cp -r lib VERSION LICENSE "${pkgdir}/usr/share/gh-accounts/"
     install -Dm644 completions/gh-accounts.bash "${pkgdir}/usr/share/bash-completion/completions/gh-accounts"
     install -Dm644 completions/gh-accounts.fish "${pkgdir}/usr/share/fish/vendor_completions.d/gh-accounts.fish"
     install -Dm644 man/gh-accounts.1 "${pkgdir}/usr/share/man/man1/gh-accounts.1"
   }
   ```

5. Build in a clean chroot (`extra-x86_64-build` or `makepkg -si`) and install locally.
6. Update `.SRCINFO` (`makepkg --printsrcinfo > .SRCINFO`) and push to the AUR.

## 5. Scoop and winget (Windows)

### Scoop

1. Add or update a bucket manifest, for example `bucket/gh-accounts.json`.
2. Point `url` at `gh-accounts-X.Y.Z-windows.zip`.
3. Set `hash` to the Windows zip SHA256.
4. Manifest sketch:

   ```json
   {
     "version": "X.Y.Z",
     "description": "Manage multiple GitHub SSH identities",
     "homepage": "https://github.com/noejunior299/gh-accounts",
     "license": "MIT",
     "url": "https://github.com/noejunior299/gh-accounts/releases/download/vX.Y.Z/gh-accounts-X.Y.Z-windows.zip",
     "hash": "REPLACE_WITH_WINDOWS_ZIP_SHA256",
     "bin": "bin\\gh-accounts.ps1",
     "checkver": "github",
     "autoupdate": {
       "url": "https://github.com/noejunior299/gh-accounts/releases/download/v$version/gh-accounts-$version-windows.zip"
     }
   }
   ```

5. Test:

   ```powershell
   scoop install .\gh-accounts.json
   gh-accounts version
   ```

### winget

1. Fork [microsoft/winget-pkgs](https://github.com/microsoft/winget-pkgs).
2. Add manifests under `manifests/n/NoeJunior/GhAccounts/X.Y.Z/`:
   - `NoeJunior.GhAccounts.yaml` (version)
   - `NoeJunior.GhAccounts.installer.yaml`
   - `NoeJunior.GhAccounts.locale.en-US.yaml`
3. Installer URL: the Windows zip from the GitHub Release.
4. `InstallerSha256`: uppercase SHA256 of that zip.
5. Validate locally:

   ```powershell
   winget validate --manifest .\manifests\n\NoeJunior\GhAccounts\X.Y.Z
   winget install --manifest .\manifests\n\NoeJunior\GhAccounts\X.Y.Z
   ```

6. Open a PR against `microsoft/winget-pkgs`.

`install.ps1` remains the supported source installer until Scoop/winget packages are published.

## 6. Demo GIF

Record a short demo after the release artifacts work, then add it near the top of `README.md`.

1. Use a clean temp home so the recording never shows real keys:

   ```bash
   export HOME="$(mktemp -d)"
   mkdir -p "${HOME}/.ssh"
   chmod 700 "${HOME}/.ssh"
   ```

2. Record with [VHS](https://github.com/charmbracelet/vhs), asciinema + agg, or Peek/LICEcap.
3. Suggested flow (20–40 seconds):
   - `gh-accounts version`
   - `gh-accounts create demo demo@example.com`
   - `gh-accounts list`
   - `gh-accounts doctor`
4. Keep the GIF under ~5 MB. Prefer 800–1000 px width.
5. Save it as `docs/demo.gif` (or similar) and embed:

   ```markdown
   ![gh-accounts demo](docs/demo.gif)
   ```

6. Watch the GIF once on GitHub to confirm text is readable.

## 7. After publishing

- [ ] README installation section mentions the new packages that actually exist
- [ ] GitHub Release notes list user-facing changes
- [ ] Close or update related issues
- [ ] Announce only after the tag, checksums, and at least one install path have been verified
