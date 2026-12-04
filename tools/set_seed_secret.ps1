$c = Get-Content -Raw 'analysis/out/har_token.txt'
$line = ($c -split "`n" | Where-Object { $_ -like 'token=*' })
$t = ($line -replace '^token=', '').Trim()
if (-not $t) { throw "token not found" }
gh secret set TAYO_SEED_TOKEN --repo world28afk/tayo-ride --body $t
Write-Output ("secret set, len=" + $t.Length)
