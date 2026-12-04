param(
    [string]$Repo = "world28afk/tayo-ride",
    [string]$Out = "dist",
    [switch]$Wait
)

$ErrorActionPreference = "Stop"

function Get-LatestRun {
    gh run list --repo $Repo --limit 1 --json databaseId,status,conclusion,displayTitle,headBranch |
        ConvertFrom-Json |
        Select-Object -First 1
}

$run = Get-LatestRun
if (-not $run) { throw "no workflow run found" }

if ($Wait -and $run.status -ne "completed") {
    Write-Host "waiting for run $($run.databaseId) ..."
    gh run watch $run.databaseId --repo $Repo --interval 15 --exit-status | Out-Null
    $run = Get-LatestRun
}

if ($run.conclusion -ne "success") {
    Write-Host "latest run: $($run.status) / $($run.conclusion)"
    Write-Host "logs: gh run view $($run.databaseId) --repo $Repo --log-failed"
    exit 1
}

if (Test-Path $Out) { Remove-Item -Recurse -Force $Out }
New-Item -ItemType Directory -Force -Path $Out | Out-Null
gh run download $run.databaseId --repo $Repo -n TayoRide-build -D $Out

Get-ChildItem -Recurse $Out | Select-Object FullName, Length | Format-Table -AutoSize
Write-Host "downloaded to $Out"
