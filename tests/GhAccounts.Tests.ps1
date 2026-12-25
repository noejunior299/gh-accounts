#Requires -Version 5.1
# Pester v5 tests for the Windows GhAccounts module.

BeforeAll {
    $script:RepoRoot = Split-Path -Parent $PSScriptRoot
    $script:ModulePath = Join-Path $script:RepoRoot "lib/GhAccounts.psm1"
    $script:CliPath = Join-Path $script:RepoRoot "bin/gh-accounts.ps1"
    $script:PwshPath = (Get-Process -Id $PID).Path

    function script:Get-IsolatedHome {
        $dir = Join-Path $TestDrive ([guid]::NewGuid().ToString("N"))
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
        New-Item -ItemType Directory -Path (Join-Path $dir ".ssh") -Force | Out-Null
        return $dir
    }

    function script:Import-IsolatedModule {
        param([string]$HomeDir)
        $env:GH_ACCOUNTS_HOME = $HomeDir
        Import-Module $script:ModulePath -Force -DisableNameChecking
        Initialize-GhAccountPaths
    }

    function script:New-TestRepo {
        param([string]$Parent)
        $repo = Join-Path $Parent "repo"
        New-Item -ItemType Directory -Path $repo -Force | Out-Null
        git -C $repo init -q | Out-Null
        git -C $repo config user.email "agent@example.com" | Out-Null
        git -C $repo config user.name "agent" | Out-Null
        Set-Content -Path (Join-Path $repo "README") -Value "init"
        git -C $repo add README | Out-Null
        git -C $repo commit -q -m "init" | Out-Null
        return $repo
    }

    function script:Get-ExitCommand {
        param([int]$Code)
        if ($env:OS -eq "Windows_NT") {
            return @("cmd.exe", "/c", "exit $Code")
        }
        return @("bash", "-c", "exit $Code")
    }
}

Describe "SSH config management" {
    BeforeEach {
        $script:HomeDir = Get-IsolatedHome
        Import-IsolatedModule -HomeDir $script:HomeDir
        Mock -ModuleName GhAccounts Confirm-Action { $true }
    }

    It "adds, lists, gets, updates, and removes an account" {
        New-GhAccount -Account "work" -Email "work@example.com" | Out-Null

        Test-KeyExists "work" | Should -BeTrue
        Test-HostExists "work" | Should -BeTrue

        $listed = @(Get-ConfigAccounts)
        $listed.Count | Should -Be 1
        $listed[0].Account | Should -Be "work"
        $listed[0].Email | Should -Be "work@example.com"
        $listed[0].Alias | Should -Be "github-work"

        $keyPath = Get-KeyPath "work"
        $keyPath | Should -Be (Join-Path (Join-Path $script:HomeDir ".ssh") "github-work")
        Test-Path $keyPath | Should -BeTrue

        Update-GhAccount -Account "work" -NewEmail "new-work@example.com"
        $updated = @(Get-ConfigAccounts)
        $updated[0].Email | Should -Be "new-work@example.com"
        (Get-Content (Join-Path (Join-Path $script:HomeDir ".ssh") "config") -Raw) |
            Should -Match "new-work@example.com"

        Remove-GhAccount -Account "work"
        Test-KeyExists "work" | Should -BeFalse
        Test-HostExists "work" | Should -BeFalse
        @(Get-ConfigAccounts).Count | Should -Be 0
    }

    It "keeps dotted account names distinct from lookalike names" {
        New-GhAccount -Account "workXprod" -Email "x@example.com" | Out-Null
        New-GhAccount -Account "work.prod" -Email "dot@example.com" | Out-Null

        Test-KeyExists "work.prod" | Should -BeTrue
        Test-KeyExists "workXprod" | Should -BeTrue
        Test-HostExists "work.prod" | Should -BeTrue
        Test-HostExists "workXprod" | Should -BeTrue

        $names = @(Get-ConfigAccounts | ForEach-Object { $_.Account })
        $names | Should -Contain "work.prod"
        $names | Should -Contain "workXprod"

        Update-GhAccount -Account "work.prod" -NewEmail "dot-new@example.com"
        $config = Get-Content (Join-Path (Join-Path $script:HomeDir ".ssh") "config") -Raw
        $config | Should -Match "work\.prod <dot-new@example.com>"
        $config | Should -Match "workXprod <x@example.com>"

        Remove-GhAccount -Account "work.prod"
        Test-KeyExists "work.prod" | Should -BeFalse
        Test-HostExists "work.prod" | Should -BeFalse
        Test-KeyExists "workXprod" | Should -BeTrue
        Test-HostExists "workXprod" | Should -BeTrue
    }
}

Describe "set-default" {
    BeforeEach {
        $script:HomeDir = Get-IsolatedHome
        Import-IsolatedModule -HomeDir $script:HomeDir
        New-GhAccount -Account "work" -Email "work@example.com" | Out-Null
        New-GhAccount -Account "personal" -Email "me@example.com" | Out-Null
    }

    It "preserves a manual Host github.com block" {
        $configPath = Join-Path (Join-Path $script:HomeDir ".ssh") "config"
        Add-Content -Path $configPath -Value @"

Host github.com
    HostName example.internal
    User git
    IdentityFile ~/.ssh/manual-key
"@

        Set-DefaultAccount -Account "work"

        $config = Get-Content $configPath -Raw
        $config | Should -Match "HostName example.internal"
        $config | Should -Match "# gh-accounts :: default <"
        ([regex]::Matches($config, "(?m)^Host github.com\s*$")).Count | Should -Be 2
    }

    It "is idempotent and replaces only the managed default block" {
        Set-DefaultAccount -Account "work"
        Set-DefaultAccount -Account "personal"
        Set-DefaultAccount -Account "personal"

        $configPath = Join-Path (Join-Path $script:HomeDir ".ssh") "config"
        $config = Get-Content $configPath -Raw
        ([regex]::Matches($config, "# gh-accounts :: default ")).Count | Should -Be 1
        $config | Should -Match "github-personal"
        $personalKey = Get-KeyPath "personal"
        $config | Should -Match ([regex]::Escape($personalKey))
    }
}

Describe "JSON export escaping" {
    BeforeEach {
        $script:HomeDir = Get-IsolatedHome
        Import-IsolatedModule -HomeDir $script:HomeDir
    }

    It "returns an empty JSON array when no accounts exist" {
        $json = & $script:PwshPath -NoProfile -File $script:CliPath export --json 2>$null | Out-String
        $json.Trim() | Should -Be "[]"
    }

    It "escapes quotes and backslashes so the payload is valid JSON" {
        New-GhAccount -Account "work" -Email "work@example.com" | Out-Null
        $weird = 'dev+"ops"\team@example.com'
        $sshDir = Join-Path $script:HomeDir ".ssh"
        $configPath = Join-Path $sshDir "config"
        $pubPath = Join-Path $sshDir "github-work.pub"

        $rewritten = Get-Content $configPath | ForEach-Object {
            if ($_ -like "# gh-accounts :: work <*") {
                "# gh-accounts :: work <$weird>"
            } else {
                $_
            }
        }
        Set-Content -Path $configPath -Value $rewritten
        Set-Content -Path $pubPath -Value "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFakeKeyMaterial $weird"

        $json = Export-GhAccountsJson | Out-String
        $parsed = $json | ConvertFrom-Json
        $entry = @($parsed)[0]
        $entry.account | Should -Be "work"
        $entry.public_key | Should -Be "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFakeKeyMaterial $weird"
        $entry.email | Should -Be $weird
        $json | Should -Match '\\"'
        { $null = $json | ConvertFrom-Json } | Should -Not -Throw
    }
}

Describe "Windows agent subcommands" {
    BeforeEach {
        $script:HomeDir = Get-IsolatedHome
        Import-IsolatedModule -HomeDir $script:HomeDir
        $script:RepoDir = New-TestRepo -Parent $TestDrive
    }

    It "hardens SSH config with IdentitiesOnly and stays idempotent" {
        Set-HardenConfig
        $configPath = Join-Path (Join-Path $script:HomeDir ".ssh") "config"
        $config = Get-Content $configPath -Raw
        $config | Should -Match "Host \*"
        $config | Should -Match "IdentitiesOnly yes"

        Set-HardenConfig
        $again = Get-Content $configPath -Raw
        ([regex]::Matches($again, "(?m)^Host \*\s*$")).Count | Should -Be 1
    }

    It "creates, lists, and destroys an agent worktree" {
        New-AgentWorktree -Agent "runner" -Repo $script:RepoDir
        $wt = Get-AgentWorktreePath -Repo $script:RepoDir -Agent "runner"
        Test-Path $wt | Should -BeTrue

        $listOutput = Get-AgentWorktreeList -Repo $script:RepoDir *>&1 | Out-String
        $listOutput | Should -Match "runner"
        $porcelain = git -C $script:RepoDir worktree list --porcelain
        ($porcelain -join "`n") | Should -Match "repo--runner"

        Remove-AgentWorktree -Agent "runner" -Repo $script:RepoDir
        Test-Path $wt | Should -BeFalse
    }

    It "removes the worktree after a successful agent run --rm" {
        New-AgentWorktree -Agent "okrun" -Repo $script:RepoDir
        $wt = Get-AgentWorktreePath -Repo $script:RepoDir -Agent "okrun"
        $cmd = Get-ExitCommand -Code 0

        $status = Invoke-AgentWorktreeRun -Agent "okrun" -Repo $script:RepoDir -RemoveAfter -CommandArgs $cmd
        $status | Should -Be 0
        Test-Path $wt | Should -BeFalse
    }

    It "removes the worktree after a failed agent run --rm and returns the exit code" {
        New-AgentWorktree -Agent "failrun" -Repo $script:RepoDir
        $wt = Get-AgentWorktreePath -Repo $script:RepoDir -Agent "failrun"
        $cmd = Get-ExitCommand -Code 42

        $status = Invoke-AgentWorktreeRun -Agent "failrun" -Repo $script:RepoDir -RemoveAfter -CommandArgs $cmd
        $status | Should -Be 42
        Test-Path $wt | Should -BeFalse
        $porcelain = git -C $script:RepoDir worktree list --porcelain
        ($porcelain -join "`n") | Should -Not -Match ([regex]::Escape($wt))
    }

    It "exposes agent help through the CLI" {
        $output = & $script:PwshPath -NoProfile -File $script:CliPath agent help 2>&1 | Out-String
        $output | Should -Match "agent create"
        $output | Should -Match "agent run"
        $output | Should -Match "agent destroy"
    }
}

Describe "Windows native launcher" {
    BeforeAll {
        $script:LauncherPath = Join-Path $script:RepoRoot "bin/gh-accounts.exe"
    }

    It "ships the launcher source and build script" {
        Join-Path $script:RepoRoot "src/windows-launcher/gh-accounts.c" | Should -Exist
        Join-Path $script:RepoRoot "scripts/build-windows-launcher.sh" | Should -Exist
        Join-Path $script:RepoRoot "bin/gh-accounts.cmd" | Should -Exist
    }

    It "prints the version through gh-accounts.exe" {
        if (-not (Test-Path $script:LauncherPath)) {
            Set-ItResult -Skipped -Because "bin/gh-accounts.exe is built by CI"
            return
        }
        $version = (Get-Content (Join-Path $script:RepoRoot "VERSION") -Raw).Trim()
        $output = & $script:LauncherPath version 2>&1 | Out-String
        $LASTEXITCODE | Should -Be 0
        $output | Should -Match ([regex]::Escape("gh-accounts v$version"))
    }

    It "matches the PowerShell CLI output" {
        if (-not (Test-Path $script:LauncherPath)) {
            Set-ItResult -Skipped -Because "bin/gh-accounts.exe is built by CI"
            return
        }
        $viaExe = (& $script:LauncherPath help 2>&1 | Out-String).Trim()
        $viaPs1 = (& $script:PwshPath -NoProfile -File $script:CliPath help 2>&1 | Out-String).Trim()
        $viaExe | Should -Be $viaPs1
    }

    It "returns the exit code of the PowerShell CLI" {
        if (-not (Test-Path $script:LauncherPath)) {
            Set-ItResult -Skipped -Because "bin/gh-accounts.exe is built by CI"
            return
        }
        & $script:LauncherPath definitely-not-a-command 2>&1 | Out-Null
        $exeCode = $LASTEXITCODE
        & $script:PwshPath -NoProfile -File $script:CliPath definitely-not-a-command 2>&1 | Out-Null
        $psCode = $LASTEXITCODE
        $exeCode | Should -Not -Be 0
        $exeCode | Should -Be $psCode
    }

    It "runs gh-accounts.cmd through cmd.exe" {
        if (-not (Test-Path $script:LauncherPath)) {
            Set-ItResult -Skipped -Because "bin/gh-accounts.exe is built by CI"
            return
        }
        $cmdPath = Join-Path $script:RepoRoot "bin/gh-accounts.cmd"
        $quoted = '"' + $cmdPath + '" version'
        $output = & cmd.exe /c $quoted 2>&1 | Out-String
        $LASTEXITCODE | Should -Be 0
        $output | Should -Match "gh-accounts v"
    }
}

Describe "import existing SSH keys" {
    BeforeEach {
        $script:HomeDir = Get-IsolatedHome
        Import-IsolatedModule -HomeDir $script:HomeDir
        $script:SshDir = Join-Path $script:HomeDir ".ssh"
        $script:KeyPath = Join-Path $script:SshDir "id_ed25519"
        ssh-keygen -t ed25519 -N '' -C "me@example.com" -f $script:KeyPath -q | Out-Null
        $script:KeyHash = (Get-FileHash -LiteralPath $script:KeyPath -Algorithm SHA256).Hash
    }

    It "registers an existing key non-interactively without changing it" {
        Import-GhAccount -Account "work" -Key $script:KeyPath -Username "octocat" -Email "me@example.com" -NonInteractive | Out-Null
        $config = Get-Content (Join-Path $script:SshDir "config") -Raw
        $config | Should -Match "(?m)^Host github-work\s*$"
        $config | Should -Match "IdentityFile ~/.ssh/id_ed25519"
        $config | Should -Match "gh-accounts :: work <me@example.com>"
        $config | Should -Match "gh-accounts-user :: work <octocat>"
        (Get-FileHash -LiteralPath $script:KeyPath -Algorithm SHA256).Hash | Should -Be $script:KeyHash
        Test-Path (Join-Path $script:SshDir "github-work") | Should -BeFalse
    }

    It "fails when the private key is missing" {
        $missing = Join-Path $script:SshDir "missing_key"
        { Import-GhAccount -Account "work" -Key $missing -Email "me@example.com" -NonInteractive } | Should -Throw "*not found*"
        Test-Path (Join-Path $script:SshDir "config") | Should -BeFalse
    }

    It "rejects a duplicate alias" {
        Import-GhAccount -Account "work" -Key $script:KeyPath -Email "me@example.com" -NonInteractive | Out-Null
        { Import-GhAccount -Account "work" -Key $script:KeyPath -Email "other@example.com" -NonInteractive } | Should -Throw "*already exists*"
        $config = Get-Content (Join-Path $script:SshDir "config") -Raw
        ([regex]::Matches($config, "(?m)^Host github-work\s*$")).Count | Should -Be 1
        (Get-FileHash -LiteralPath $script:KeyPath -Algorithm SHA256).Hash | Should -Be $script:KeyHash
    }

    It "prints JSON for a non-interactive import" {
        $json = & $script:PwshPath -NoProfile -File $script:CliPath import work --key $script:KeyPath --username octocat --email me@example.com --json --non-interactive 2>$null | Out-String
        $LASTEXITCODE | Should -Be 0
        $json = $json.Substring($json.IndexOf("{"))
        $parsed = $json | ConvertFrom-Json
        $parsed.account | Should -Be "work"
        $parsed.username | Should -Be "octocat"
        $parsed.imported | Should -BeTrue
        $parsed.host_alias | Should -Be "github-work"
    }

    It "lists discovered keys with --scan --json" {
        $json = & $script:PwshPath -NoProfile -File $script:CliPath import --scan --json 2>$null | Out-String
        $LASTEXITCODE | Should -Be 0
        $json | Should -Match "id_ed25519"
    }

    It "fails without --key when non-interactive" {
        & $script:PwshPath -NoProfile -File $script:CliPath import work --non-interactive 2>$null | Out-Null
        $LASTEXITCODE | Should -Not -Be 0
    }
}
