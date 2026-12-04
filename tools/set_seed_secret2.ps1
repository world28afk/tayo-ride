$t = (Get-Content -Raw 'analysis/out/har2_token.txt').Trim()
if (-not $t) { throw "token not found" }
gh secret set TAYO_SEED_TOKEN --repo world28afk/tayo-ride --body $t
Write-Output ("secret set, len=" + $t.Length)
