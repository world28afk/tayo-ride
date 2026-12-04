param(
    [string]$Repo = "world28afk/tayo-ride",
    [string]$Out = "dist",
    [switch]$Wait
)

$ErrorActionPreference = "Stop"

function Get-Run([string]$Filter) {
    $json = gh run list --repo $Repo --limit 10 --json databaseId,status,conclusion,headBranch | ConvertFrom-Json
    if ($Filter -eq "success") {
        return $json | Where-Object { $_.conclusion -eq "success" } | Select-Object -First 1
    }
    return $json | Select-Object -First 1
}

$run = Get-Run "any"
if (-not $run) { throw "no workflow run found" }

if ($Wait -and $run.status -ne "completed") {
    Write-Host "waiting for run $($run.databaseId) ..."
    gh run watch $run.databaseId --repo $Repo --interval 15 --exit-status | Out-Null
    $run = Get-Run "success"
} else {
    $run = Get-Run "success"
}

if (-not $run) {
    Write-Host "no successful run found; check: gh run list --repo $Repo"
    exit 1
}

if (Test-Path $Out) { Remove-Item -Recurse -Force $Out }
New-Item -ItemType Directory -Force -Path $Out | Out-Null
gh run download $run.databaseId --repo $Repo -n TayoRide-build -D $Out

Get-ChildItem -Recurse $Out | Select-Object FullName, Length | Format-Table -AutoSize
Write-Host "downloaded run $($run.databaseId) to $Out"
