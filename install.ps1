<#
.SYNOPSIS
    Install gh-accounts for Windows (PowerShell).
.DESCRIPTION
    Copies gh-accounts module and CLI to $env:ProgramFiles\gh-accounts\,
    adds a gh-accounts.cmd wrapper to the PATH, so you can run:
      gh-accounts help
    from any terminal.

    Supports both local execution (from a cloned repo) and remote
    installation via:
      iwr -UseBasicParsing https://.../install.ps1 | iex

    Remote installs download the pinned GitHub Release archive and verify
    it against SHA256SUMS. Override the version with -Version or
    $env:GH_ACCOUNTS_VERSION.
#>

#Requires -Version 5.1

param(
    [string]$Version = ""
)

# Explicit admin check (works even when piped via iex)
$currentPrincipal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $currentPrincipal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host "FATAL: Administrator privileges required. Run PowerShell as Administrator and try again." -ForegroundColor Red
    exit 1
}

$CLR_GREEN = "$([char]0x1b)[0;32m"
$CLR_CYAN = "$([char]0x1b)[0;36m"
$CLR_RED = "$([char]0x1b)[0;31m"
$CLR_YELLOW = "$([char]0x1b)[0;33m"
$CLR_BOLD = "$([char]0x1b)[1m"
$CLR_RESET = "$([char]0x1b)[0m"

function info    { Write-Host "$CLR_CYAN[info]$CLR_RESET    $args" }
function success { Write-Host "$CLR_GREEN[success]$CLR_RESET $args" }
function warn    { Write-Host "$CLR_YELLOW[warn]$CLR_RESET    $args" }
function error   { Write-Host "$CLR_RED[error]$CLR_RESET   $args" -ForegroundColor Red }
function die     { error $args; exit 1 }

function Get-ReleaseTag {
    param([string]$Value)
    if ([string]::IsNullOrWhiteSpace($Value)) { return "v1.1.0" }
    if ($Value.StartsWith("v")) { return $Value }
    return "v$Value"
}

function Get-ReleaseVersion {
    param([string]$Value)
    $tag = Get-ReleaseTag $Value
    if ($tag.StartsWith("v")) { return $tag.Substring(1) }
    return $tag
}

function Get-Sha256Hex {
    param([string]$Path)
    return (Get-FileHash -Algorithm SHA256 -Path $Path).Hash.ToLowerInvariant()
}

function Get-ExpectedChecksum {
    param(
        [string]$SumsPath,
        [string]$FileName
    )
    foreach ($line in Get-Content -Path $SumsPath) {
        $trimmed = $line.Trim()
        if (-not $trimmed) { continue }
        $parts = $trimmed -split '\s+', 2
        if ($parts.Count -lt 2) { continue }
        $listed = $parts[1].TrimStart('*')
        $listedName = Split-Path -Leaf $listed
        if ($listedName -eq $FileName) {
            return $parts[0].ToLowerInvariant()
        }
    }
    return $null
}

function Assert-Sha256 {
    param(
        [string]$ArchivePath,
        [string]$SumsPath
    )
    $fileName = Split-Path -Leaf $ArchivePath
    $expected = Get-ExpectedChecksum -SumsPath $SumsPath -FileName $fileName
    if (-not $expected) {
        die "SHA256SUMS does not contain an entry for $fileName."
    }
    $actual = Get-Sha256Hex -Path $ArchivePath
    if ($actual -ne $expected) {
        die "Checksum verification failed for $fileName."
    }
}

function Copy-OrDownload {
    param(
        [string]$Source,
        [string]$Destination
    )
    $parentDir = Split-Path -Parent $Destination
    if (-not (Test-Path $parentDir)) {
        New-Item -ItemType Directory -Path $parentDir -Force | Out-Null
    }

    if (Test-Path -LiteralPath $Source) {
        Copy-Item -LiteralPath $Source -Destination $Destination -Force
        return
    }

    if ($Source.StartsWith("file://")) {
        $localPath = $Source.Substring(7)
        if (-not (Test-Path -LiteralPath $localPath)) {
            die "Failed to read $Source"
        }
        Copy-Item -LiteralPath $localPath -Destination $Destination -Force
        return
    }

    try {
        Invoke-WebRequest -UseBasicParsing -Uri $Source -OutFile $Destination -ErrorAction Stop
    } catch {
        die "Failed to download $Source`: $_"
    }
}

if (-not $Version) {
    if ($env:GH_ACCOUNTS_VERSION) {
        $Version = $env:GH_ACCOUNTS_VERSION
    } else {
        $Version = "v1.1.0"
    }
}

$releaseBase = if ($env:GH_ACCOUNTS_RELEASE_BASE) {
    $env:GH_ACCOUNTS_RELEASE_BASE.TrimEnd('/')
} else {
    "https://github.com/noejunior299/gh-accounts/releases/download"
}

# ---------------------------------------------------------------------------
# Resolve source directory (local clone or download from GitHub)
# ---------------------------------------------------------------------------
$sourceDir = $null

# Try local — running from a cloned repo
if ($MyInvocation.MyCommand.Path) {
    $scriptParent = Split-Path -Parent $MyInvocation.MyCommand.Path
    if (Test-Path (Join-Path $scriptParent "bin\gh-accounts.ps1")) {
        $sourceDir = $scriptParent
    }
}

if (-not $sourceDir) {
    $tag = Get-ReleaseTag $Version
    $releaseVersion = Get-ReleaseVersion $Version
    $archiveName = "gh-accounts-$releaseVersion-windows.zip"
    $tmpDir = Join-Path $env:TEMP "gh-accounts-install"
    if (Test-Path $tmpDir) { Remove-Item $tmpDir -Recurse -Force -ErrorAction SilentlyContinue }
    New-Item -ItemType Directory -Path $tmpDir -Force | Out-Null

    $archivePath = Join-Path $tmpDir $archiveName
    $sumsPath = Join-Path $tmpDir "SHA256SUMS"
    $releaseRoot = "$releaseBase/$tag"

    info "Downloading gh-accounts $tag from GitHub Releases..."
    Copy-OrDownload -Source "$releaseRoot/$archiveName" -Destination $archivePath
    Copy-OrDownload -Source "$releaseRoot/SHA256SUMS" -Destination $sumsPath
    Assert-Sha256 -ArchivePath $archivePath -SumsPath $sumsPath
    info "Verified SHA-256 checksum for $archiveName."

    try {
        Expand-Archive -LiteralPath $archivePath -DestinationPath $tmpDir -Force
    } catch {
        die "Failed to extract $archiveName`: $_"
    }

    $extracted = Join-Path $tmpDir "gh-accounts-$releaseVersion"
    if (-not (Test-Path (Join-Path $extracted "bin\gh-accounts.ps1"))) {
        $candidate = Get-ChildItem -Path $tmpDir -Directory | Select-Object -First 1
        if ($candidate) { $extracted = $candidate.FullName }
    }
    if (-not (Test-Path (Join-Path $extracted "bin\gh-accounts.ps1"))) {
        die "Release archive did not contain bin\gh-accounts.ps1."
    }

    $sourceDir = $extracted
}

$installDir = "$env:ProgramFiles\gh-accounts"

Write-Host "$CLR_CYAN"
Write-Host @'
        __                               __
  ___ _/ /  ___ _______ ___  __ _____   / /____
 / _ `/ _ \/ _ `/ __/ __/ _ \/ // / _ \/ __(_-<
 \_, /_//_/\_,_/\__/\__/\___/\_,_/_//_/\__/___/
/___/
'@
Write-Host "$CLR_RESET"
Write-Host "  ${CLR_BOLD}Installer (PowerShell)${CLR_RESET}"
Write-Host ""

info "Installing gh-accounts to $installDir..."

# Remove previous installation
if (Test-Path $installDir) {
    Remove-Item $installDir -Recurse -Force
}

# Create directories
New-Item -ItemType Directory -Path "$installDir\bin" -Force | Out-Null
New-Item -ItemType Directory -Path "$installDir\lib" -Force | Out-Null

# Copy files
Copy-Item "$sourceDir\bin\gh-accounts.ps1" "$installDir\bin\gh-accounts.ps1" -Force
# Native launcher (v1.1.0+). Older release archives do not include it.
if (Test-Path "$sourceDir\bin\gh-accounts.exe") {
    Copy-Item "$sourceDir\bin\gh-accounts.exe" "$installDir\bin\gh-accounts.exe" -Force
}
Copy-Item "$sourceDir\lib\GhAccounts.psm1" "$installDir\lib\GhAccounts.psm1" -Force
Copy-Item "$sourceDir\lib\GhAccounts.psd1" "$installDir\lib\GhAccounts.psd1" -Force
if (Test-Path "$sourceDir\VERSION") {
    Copy-Item "$sourceDir\VERSION" "$installDir\VERSION" -Force
}
if (Test-Path "$sourceDir\LICENSE") {
    Copy-Item "$sourceDir\LICENSE" "$installDir\LICENSE" -Force
}

# Create gh-accounts.cmd wrapper so users can run `gh-accounts`
if (Test-Path "$sourceDir\bin\gh-accounts.cmd") {
    Copy-Item "$sourceDir\bin\gh-accounts.cmd" "$installDir\bin\gh-accounts.cmd" -Force
} else {
    $cmdWrapper = "@echo off
powershell -ExecutionPolicy Bypass -File " + '"%~dp0\gh-accounts.ps1"' + " %*"
    $cmdWrapper | Out-File -FilePath "$installDir\bin\gh-accounts.cmd" -Encoding ASCII -Force
}

# Remove legacy wrappers
Remove-Item "$installDir\bin\gh-accounts.bat" -ErrorAction SilentlyContinue

# Add to PATH
$userPath = [Environment]::GetEnvironmentVariable("PATH", "User")
$binPath = "$installDir\bin"
if ($userPath -notlike "*$binPath*") {
    $newPath = if ($userPath) { "$userPath;$binPath" } else { $binPath }
    [Environment]::SetEnvironmentVariable("PATH", $newPath, "User")
    info "Added $binPath to user PATH."
} else {
    info "$binPath is already in PATH."
}

# Also add to current session
$env:Path = "$env:Path;$binPath"

Write-Host ""
success "gh-accounts installed successfully!"
Write-Host ""
$versionFile = "$installDir\VERSION"
if (Test-Path $versionFile) {
    $v = (Get-Content $versionFile -Raw).Trim()
    Write-Host "  Version: $v"
}
Write-Host ""
Write-Host "  Run:  gh-accounts help"
Write-Host ""
warn "You may need to restart your terminal for PATH changes to take effect."
warn "OpenSSH Client is required. Install with:"
Write-Host "    Add-WindowsCapability -Online -Name OpenSSH.Client~~~~0.0.1.0"
Write-Host ""

# Clean up temp download
if ($sourceDir -like "$env:TEMP\gh-accounts-install*") {
    Remove-Item (Join-Path $env:TEMP "gh-accounts-install") -Recurse -Force -ErrorAction SilentlyContinue
}
