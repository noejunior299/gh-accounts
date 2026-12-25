<#
.SYNOPSIS
    GitHub SSH Account Manager — manage multiple GitHub SSH identities on Windows.
.DESCRIPTION
    gh-accounts automates SSH key and config management for multiple GitHub accounts.
    Create, delete, update, list, test and switch between identities.
    Works natively on Windows 10/11 with OpenSSH Client.
.LINK
    https://github.com/noejunior299/gh-accounts
#>

#Requires -Version 5.1

# ---------------------------------------------------------------------------
# Resolve library path and import module
# ---------------------------------------------------------------------------
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$modulePath = Join-Path (Join-Path (Join-Path $scriptDir "..") "lib") "GhAccounts.psm1"
$resolvedModule = Resolve-Path $modulePath -ErrorAction SilentlyContinue

if (-not $resolvedModule) {
    # Installed location: $env:ProgramFiles\gh-accounts\lib\GhAccounts.psm1
    $installedModule = "$env:ProgramFiles\gh-accounts\lib\GhAccounts.psm1"
    if (Test-Path $installedModule) {
        $resolvedModule = $installedModule
    } else {
        Write-Host "FATAL: Cannot locate GhAccounts.psm1 library module." -ForegroundColor Red
        exit 1
    }
}

try {
    Import-Module $resolvedModule -Force -DisableNameChecking -ErrorAction Stop
} catch {
    Write-Host "FATAL: Failed to import module: $_" -ForegroundColor Red
    exit 1
}

# ---------------------------------------------------------------------------
# Help
# ---------------------------------------------------------------------------
function Show-Help {
    Show-Banner
    Write-Host @'
  USAGE
    gh-accounts.ps1 <command> [arguments] [options]

  COMMANDS
    create <name> <email>        Create a new GitHub SSH account
    import <alias> [options]     Import an existing SSH key (never modifies the key)
    list                         List all configured accounts
    delete <name>                Delete an account and its keys
    update <name> --email <addr> Update account email
    switch <name> [--global]     Set git user.name/email for current repo or globally
    set-default <name>           Set account as default for github.com (no prefix needed)
    test <name>                  Test SSH authentication
    agent-status                 Show agent key breakdown
    agent-load <name>            Load a key into ssh-agent on demand
    agent-clean                  Remove GitHub keys from ssh-agent
    agent-reset                  Clean agent + reconfigure
    harden                       Add IdentitiesOnly yes to SSH config
    agent status                 Show agent key breakdown
    agent load <name>            Load a key into ssh-agent on demand
    agent clean                  Remove GitHub keys from ssh-agent
    agent reset                  Clean agent + reconfigure
    agent harden                 Add IdentitiesOnly yes to SSH config
    agent create <name> [repo] [--account <acct>]   Isolated worktree per AI agent
    agent list [repo]            List agent worktrees and their identity
    agent run <name> -- <cmd>    Run a command inside an agent worktree (--rm to clean up)
    agent destroy <name>         Remove an agent worktree
    agent help                   Show agent subcommand help
    backup                       Create a manual backup
    restore                      Restore from a backup
    doctor                       Run diagnostic checks
    split-mode enable            Enable per-account config files
    split-mode disable           Merge back into unified config
    merge-configs                Merge split configs into unified config
    export --json                Export accounts as JSON
    version                      Print version
    help                         Show this help message

  EXAMPLES
    gh-accounts.ps1 create work work@company.com
    gh-accounts.ps1 create personal me@gmail.com
    gh-accounts.ps1 import work --key ~/.ssh/id_ed25519 --username octocat --email me@example.com
    gh-accounts.ps1 import --scan
    gh-accounts.ps1 list
    gh-accounts.ps1 test work
    gh-accounts.ps1 update work --email new@company.com
    gh-accounts.ps1 delete personal
    gh-accounts.ps1 switch work
    gh-accounts.ps1 switch work --global
    gh-accounts.ps1 set-default work
    gh-accounts.ps1 agent-status
    gh-accounts.ps1 agent-load work
    gh-accounts.ps1 agent-clean
    gh-accounts.ps1 harden
    gh-accounts.ps1 agent create work . --account work
    gh-accounts.ps1 agent list
    gh-accounts.ps1 agent run work -- git status
    gh-accounts.ps1 agent destroy work
    gh-accounts.ps1 split-mode enable
    gh-accounts.ps1 export --json

  DOCUMENTATION
    https://github.com/noejunior299/gh-accounts

'@
}

# ---------------------------------------------------------------------------
# Command router
# ---------------------------------------------------------------------------
function Main {
    param([string[]]$ScriptArgs)

    $command = if ($ScriptArgs.Count -gt 0) { $ScriptArgs[0] } else { "help" }
    $remaining = @()
    if ($ScriptArgs.Count -gt 1) {
        $remaining = $ScriptArgs[1..($ScriptArgs.Count - 1)]
    }

    switch ($command) {
        "create" {
            Show-Banner
            if ($remaining.Count -lt 2) {
                Write-Error "Usage: gh-accounts.ps1 create <account_name> <email>"
                exit 1
            }
            New-GhAccount -Account $remaining[0] -Email $remaining[1]
        }

        "import" {
            $name = ""
            $key = ""
            $email = ""
            $username = ""
            $json = $false
            $nonInteractive = $false
            $scan = $false
            $i = 0
            while ($i -lt $remaining.Count) {
                $arg = $remaining[$i]
                switch -Regex ($arg) {
                    '^--key$' {
                        if ($i + 1 -ge $remaining.Count) { Write-Error "Missing value for --key"; exit 1 }
                        $key = $remaining[$i + 1]; $i += 2; continue
                    }
                    '^--key=' { $key = $arg.Substring(6); $i++; continue }
                    '^--email$' {
                        if ($i + 1 -ge $remaining.Count) { Write-Error "Missing value for --email"; exit 1 }
                        $email = $remaining[$i + 1]; $i += 2; continue
                    }
                    '^--email=' { $email = $arg.Substring(8); $i++; continue }
                    '^--username$' {
                        if ($i + 1 -ge $remaining.Count) { Write-Error "Missing value for --username"; exit 1 }
                        $username = $remaining[$i + 1]; $i += 2; continue
                    }
                    '^--username=' { $username = $arg.Substring(11); $i++; continue }
                    '^--json$' { $json = $true; $i++; continue }
                    '^--non-interactive$' { $nonInteractive = $true; $i++; continue }
                    '^--scan$' { $scan = $true; $i++; continue }
                    '^-' { Write-Error "Unknown option: $arg"; exit 1 }
                    default {
                        if ([string]::IsNullOrEmpty($name)) { $name = $arg }
                        else { Write-Error "Unexpected argument: $arg"; exit 1 }
                        $i++
                        continue
                    }
                }
            }
            if (-not $json) { Show-Banner }
            Import-GhAccount -Account $name -Key $key -Email $email -Username $username -Json:$json -NonInteractive:$nonInteractive -Scan:$scan
        }

        { $_ -in "list", "ls" } {
            Show-Banner
            Get-GhAccounts
        }

        { $_ -in "delete", "rm" } {
            Show-Banner
            if ($remaining.Count -lt 1) {
                Write-Error "Usage: gh-accounts.ps1 delete <account_name>"
                exit 1
            }
            Remove-GhAccount -Account $remaining[0]
        }

        "update" {
            Show-Banner
            $name = $null
            $email = $null
            $i = 0
            while ($i -lt $remaining.Count) {
                switch ($remaining[$i]) {
                    "--email" {
                        $i++
                        if ($i -ge $remaining.Count) {
                            Write-Error "Missing value for --email"
                            exit 1
                        }
                        $email = $remaining[$i]
                    }
                    default {
                        if ($null -eq $name) { $name = $remaining[$i] }
                        else {
                            Write-Error "Unknown option: $($remaining[$i])"
                            exit 1
                        }
                    }
                }
                $i++
            }
            if (-not $name -or -not $email) {
                Write-Error "Usage: gh-accounts.ps1 update <account_name> --email <new_email>"
                exit 1
            }
            Update-GhAccount -Account $name -NewEmail $email
        }

        "switch" {
            Show-Banner
            $name = $null
            $scope = "local"
            foreach ($arg in $remaining) {
                switch ($arg) {
                    "--global" { $scope = "global" }
                    default {
                        if ($null -eq $name) { $name = $arg }
                        else {
                            Write-Error "Unknown option: $arg"
                            exit 1
                        }
                    }
                }
            }
            if (-not $name) {
                Write-Error "Usage: gh-accounts.ps1 switch <account_name> [--global]"
                exit 1
            }
            Switch-GhAccount -Account $name -Scope $scope
        }

        "set-default" {
            Show-Banner
            if ($remaining.Count -lt 1) {
                Write-Error "Usage: gh-accounts.ps1 set-default <account_name>"
                exit 1
            }
            if ($remaining.Count -gt 1) {
                Write-Error "Too many arguments. Usage: gh-accounts.ps1 set-default <account_name>"
                exit 1
            }
            Set-DefaultAccount -Account $remaining[0]
        }

        "test" {
            Show-Banner
            if ($remaining.Count -lt 1) {
                Write-Error "Usage: gh-accounts.ps1 test <account_name>"
                exit 1
            }
            Test-GhAccount -Account $remaining[0]
        }

        "agent-status" {
            Show-Banner
            Get-AgentStatus
        }

        "agent-load" {
            Show-Banner
            if ($remaining.Count -lt 1) {
                Write-Error "Usage: gh-accounts.ps1 agent-load <account_name>"
                exit 1
            }
            Add-AgentKey -Account $remaining[0]
        }

        "agent-clean" {
            Show-Banner
            Clear-Agent
        }

        "agent-reset" {
            Show-Banner
            Reset-Agent
        }

        "harden" {
            Show-Banner
            Set-HardenConfig
        }

        "agent" {
            Show-Banner
            if ($remaining.Count -lt 1) {
                Show-AgentHelp
                exit 1
            }
            $action = $remaining[0]
            $agentArgs = @()
            if ($remaining.Count -gt 1) {
                $agentArgs = @($remaining[1..($remaining.Count - 1)])
            }
            switch ($action) {
                "status" {
                    Get-AgentStatus
                }
                "load" {
                    if ($agentArgs.Count -lt 1) {
                        Write-Error "Usage: gh-accounts.ps1 agent load <account_name>"
                        exit 1
                    }
                    Add-AgentKey -Account $agentArgs[0]
                }
                "clean" {
                    Clear-Agent
                }
                "reset" {
                    Reset-Agent
                }
                "harden" {
                    Set-HardenConfig
                }
                "create" {
                    if ($agentArgs.Count -lt 1) {
                        Write-Error "Usage: gh-accounts.ps1 agent create <agent> [repo] [--account <account>]"
                        exit 1
                    }
                    $agentName = $agentArgs[0]
                    $repoArg = ""
                    $account = ""
                    $i = 1
                    while ($i -lt $agentArgs.Count) {
                        if ($agentArgs[$i] -eq "--account") {
                            $i++
                            if ($i -ge $agentArgs.Count) {
                                Write-Error "Missing value for --account"
                                exit 1
                            }
                            $account = $agentArgs[$i]
                        } elseif ([string]::IsNullOrWhiteSpace($repoArg)) {
                            $repoArg = $agentArgs[$i]
                        } else {
                            Write-Error "Unexpected argument: $($agentArgs[$i])"
                            exit 1
                        }
                        $i++
                    }
                    New-AgentWorktree -Agent $agentName -Repo $repoArg -Account $account
                }
                "list" {
                    $repoArg = ""
                    if ($agentArgs.Count -gt 0) {
                        $repoArg = $agentArgs[0]
                    }
                    Get-AgentWorktreeList -Repo $repoArg
                }
                "run" {
                    if ($agentArgs.Count -lt 1) {
                        Write-Error "Usage: gh-accounts.ps1 agent run <agent> [repo] [--rm] -- <command>"
                        exit 1
                    }
                    $agentName = $agentArgs[0]
                    $repoArg = ""
                    $rmAfter = $false
                    $cmd = @()
                    $parse = $true
                    $i = 1
                    while ($i -lt $agentArgs.Count) {
                        $tok = $agentArgs[$i]
                        if ($parse -and $tok -eq "--") {
                            $parse = $false
                            $i++
                            continue
                        }
                        if ($parse) {
                            if ($tok -eq "--rm") {
                                $rmAfter = $true
                            } elseif ([string]::IsNullOrWhiteSpace($repoArg)) {
                                $repoArg = $tok
                            } else {
                                Write-Error "Unexpected argument: $tok"
                                exit 1
                            }
                        } else {
                            $cmd += $tok
                        }
                        $i++
                    }
                    if ($cmd.Count -eq 0) {
                        Write-Error "Usage: gh-accounts.ps1 agent run <agent> [repo] [--rm] -- <command>"
                        exit 1
                    }
                    $code = Invoke-AgentWorktreeRun -Agent $agentName -Repo $repoArg -RemoveAfter:$rmAfter -CommandArgs $cmd
                    if ($code -ne 0) {
                        exit $code
                    }
                }
                "destroy" {
                    if ($agentArgs.Count -lt 1) {
                        Write-Error "Usage: gh-accounts.ps1 agent destroy <agent> [repo]"
                        exit 1
                    }
                    $repoArg = ""
                    if ($agentArgs.Count -gt 1) {
                        $repoArg = $agentArgs[1]
                    }
                    Remove-AgentWorktree -Agent $agentArgs[0] -Repo $repoArg
                }
                { $_ -in "help", "--help", "-h" } {
                    Show-AgentHelp
                }
                default {
                    Write-Error "Usage: gh-accounts.ps1 agent <status|load|clean|reset|harden|create|list|run|destroy|help> ..."
                    exit 1
                }
            }
        }

        "backup" {
            Show-Banner
            Backup-Create
        }

        "restore" {
            Show-Banner
            Restore-Backup
        }

        "doctor" {
            Show-Banner
            Invoke-Doctor
        }

        "split-mode" {
            Show-Banner
            if ($remaining.Count -lt 1) {
                Write-Error "Usage: gh-accounts.ps1 split-mode <enable|disable>"
                exit 1
            }
            switch ($remaining[0]) {
                "enable" { Enable-SplitMode }
                "disable" { Disable-SplitMode }
                default {
                    Write-Error "Usage: gh-accounts.ps1 split-mode <enable|disable>"
                    exit 1
                }
            }
        }

        "merge-configs" {
            Show-Banner
            Merge-Configs
        }

        "export" {
            if ($remaining.Count -lt 1 -or $remaining[0] -ne "--json") {
                Write-Error "Usage: gh-accounts.ps1 export --json"
                exit 1
            }
            Export-GhAccountsJson
        }

        { $_ -in "version", "--version", "-v" } {
            $v = Get-GhVersion
            Write-Host "gh-accounts v$v"
        }

        { $_ -in "help", "--help", "-h" } {
            Show-Help
        }

        default {
            Write-Error "Unknown command: $command"
            Write-Host ""
            Show-Help
            exit 1
        }
    }
}

# ---------------------------------------------------------------------------
# Entry point
# ---------------------------------------------------------------------------
try {
    Main -ScriptArgs $args
} catch {
    Write-Error $_.Exception.Message
    exit 1
}
