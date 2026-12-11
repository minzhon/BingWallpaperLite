<#
.SYNOPSIS
    Uninstall the daily wallpaper refresh task.

.DESCRIPTION
    Removes the BingWallpaperLite-Daily scheduled task and the generated
    run-hidden.vbs launcher. The current wallpaper is left untouched.

.PARAMETER RemoveData
    Also delete the data folder (downloaded images, state.json, log.txt).

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File .\uninstall.ps1

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File .\uninstall.ps1 -RemoveData
#>
[CmdletBinding()]
param(
    [switch]$RemoveData
)

$ErrorActionPreference = 'Stop'

$Root     = Split-Path -Parent $MyInvocation.MyCommand.Path
$Launcher = Join-Path $Root 'run-hidden.vbs'
$TaskName = 'BingWallpaperLite-Daily'

$task = Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
if ($task) {
    try {
        if ($task.State -eq 'Running') { Stop-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue }
        Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction Stop
        Write-Host "Scheduled task removed: $TaskName"
    } catch {
        Write-Warning "Cannot remove the task '$TaskName': $($_.Exception.Message)"
        Write-Warning 'It was created by an administrator; run this script as Administrator, or use:'
        Write-Warning "  schtasks /Delete /TN `"$TaskName`" /F"
        throw
    }
} else {
    Write-Host "Scheduled task not present: $TaskName"
}

if (Test-Path -LiteralPath $Launcher) {
    Remove-Item -LiteralPath $Launcher -Force
    Write-Host "Launcher removed: $Launcher"
}

if ($RemoveData) {
    $data = Join-Path $Root 'data'
    if (Test-Path -LiteralPath $data) {
        Remove-Item -LiteralPath $data -Recurse -Force
        Write-Host "Data folder removed: $data"
    }
}

Write-Host 'Uninstall complete. The current wallpaper is kept as it is.'
