$RepoRoot = Split-Path -Parent $PSScriptRoot

Describe 'Hidden launcher' {
    It 'waits for PowerShell and returns exit code <ExitCode>' -TestCases @(
        @{ ExitCode = 0 }
        @{ ExitCode = 7 }
    ) {
        param($ExitCode)

        $tokens = $null
        $parseErrors = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseFile(
            (Join-Path $RepoRoot 'install.ps1'), [ref]$tokens, [ref]$parseErrors
        )
        $assignment = $ast.Find({
            param($node)
            $node -is [System.Management.Automation.Language.AssignmentStatementAst] -and
                $node.Left.Extent.Text -eq '$vbs'
        }, $true)
        $launcher = Join-Path $TestDrive 'run-hidden.vbs'
        $marker = Join-Path $TestDrive 'finished.txt'
        Remove-Item -LiteralPath $marker -ErrorAction SilentlyContinue
        [System.IO.File]::WriteAllText($launcher, $assignment.Right.Expression.Value)
        @"
Start-Sleep -Seconds 1
Set-Content -LiteralPath (Join-Path `$PSScriptRoot 'finished.txt') -Value 'finished'
exit $ExitCode
"@ | Set-Content -LiteralPath (Join-Path $TestDrive 'BingWallpaperLite.ps1')

        $process = Start-Process -FilePath "$env:SystemRoot\System32\wscript.exe" `
            -ArgumentList ('//B "{0}"' -f $launcher) -PassThru
        try {
            if (-not $process.WaitForExit(15000)) {
                Stop-Process -Id $process.Id -Force
                throw 'Hidden launcher did not finish within 15 seconds.'
            }
            $process.ExitCode | Should Be $ExitCode
            Test-Path -LiteralPath $marker | Should Be $true
        } finally {
            $process.Dispose()
        }
    }
}

Describe 'Uninstall cleanup' {
    BeforeEach {
        Copy-Item -LiteralPath (Join-Path $RepoRoot 'uninstall.ps1') -Destination $TestDrive
        Set-Content -LiteralPath (Join-Path $TestDrive 'run-hidden.vbs') -Value 'launcher'
        New-Item -Path (Join-Path $TestDrive 'data') -ItemType Directory -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $TestDrive 'data\state.json') -Value '{}'
        Mock Get-ScheduledTask { [pscustomobject]@{ State = 'Ready' } }
        Mock Unregister-ScheduledTask {}
        Mock Stop-ScheduledTask {}
        Mock Write-Host {}
    }

    It 'preserves launcher and data when unregistering fails' {
        Mock Unregister-ScheduledTask { throw 'Simulated access denied' }

        { & (Join-Path $TestDrive 'uninstall.ps1') -RemoveData } |
            Should Throw 'Simulated access denied'

        Get-Content -LiteralPath (Join-Path $TestDrive 'run-hidden.vbs') | Should Be 'launcher'
        Get-Content -LiteralPath (Join-Path $TestDrive 'data\state.json') | Should Be '{}'
        Assert-MockCalled Write-Host -Times 0 -Exactly -ParameterFilter {
            $Object -like 'Uninstall complete*'
        }
    }

    It 'removes the launcher but keeps data by default' {
        & (Join-Path $TestDrive 'uninstall.ps1')

        Assert-MockCalled Unregister-ScheduledTask -Times 1 -Exactly -Scope It
        Test-Path -LiteralPath (Join-Path $TestDrive 'run-hidden.vbs') | Should Be $false
        Test-Path -LiteralPath (Join-Path $TestDrive 'data\state.json') | Should Be $true
    }

    It 'removes data when requested, even if the task is already absent' {
        Mock Get-ScheduledTask { $null }

        & (Join-Path $TestDrive 'uninstall.ps1') -RemoveData

        Assert-MockCalled Unregister-ScheduledTask -Times 0 -Exactly -Scope It
        Test-Path -LiteralPath (Join-Path $TestDrive 'run-hidden.vbs') | Should Be $false
        Test-Path -LiteralPath (Join-Path $TestDrive 'data') | Should Be $false
    }
}
