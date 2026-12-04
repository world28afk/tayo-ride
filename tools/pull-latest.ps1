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
if (-not $run) { throw "没有找到任何 workflow run" }

if ($Wait -and $run.status -ne "completed") {
    Write-Host "等待 run $($run.databaseId) 完成…"
    gh run watch $run.databaseId --repo $Repo --interval 15 --exit-status | Out-Null
    $run = Get-LatestRun
}

if ($run.conclusion -ne "success") {
    Write-Host "最新 run 状态：$($run.status) / $($run.conclusion)"
    Write-Host "日志：gh run view $($run.databaseId) --repo $Repo --log-failed"
    exit 1
}

New-Item -ItemType Directory -Force -Path $Out | Out-Null
gh run download $run.databaseId --repo $Repo -n TayoRide-build -D $Out

Get-ChildItem -Recurse $Out | Select-Object FullName, Length | Format-Table -AutoSize
Write-Host "已下载到 $Out"
