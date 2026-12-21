# end-to-end test: get upload link -> upload -> poll until the report appears
# exits 1 on failure so CI (GitHub Actions) marks the run as failed
$ErrorActionPreference = "Stop"

$tfDir  = Join-Path $PSScriptRoot "terraform"
$sample = Join-Path $PSScriptRoot "sample.csv"
$name   = "test-$(Get-Date -Format HHmmss).csv"
$api    = terraform "-chdir=$tfDir" output -raw api_endpoint

# real AWS with enable_api_auth: pass a Cognito token via $env:API_TOKEN (floci/CI: not set = no header)
$headers = @{}
if ($env:API_TOKEN) { $headers["Authorization"] = "Bearer $($env:API_TOKEN)" }

Write-Host "1. asking API for upload link for $name"
$body = @{ file_name = $name } | ConvertTo-Json
$res  = Invoke-RestMethod -Method Post -Uri "$api/upload" -ContentType "application/json" -Body $body -Headers $headers

Write-Host "2. uploading sample.csv"
Invoke-WebRequest -Uri $res.upload_url -Method Put -InFile $sample -UseBasicParsing | Out-Null

Write-Host "3. waiting for processing (up to 120s, first run is slow = cold start)"
$deadline = (Get-Date).AddSeconds(120)
while ((Get-Date) -lt $deadline) {
    try {
        $report = Invoke-RestMethod -Uri "$api/reports/$name" -Headers $headers
    } catch {
        Start-Sleep -Seconds 5
        continue
    }
    # don't just check "a report exists" - check it's CORRECT
    if ($report.row_count -eq 5 -and $report.column_count -eq 5) {
        Write-Host "PASS: $($report.row_count) rows, $($report.column_count) columns" -ForegroundColor Green
        exit 0
    }
    Write-Host "FAIL: wrong numbers - rows=$($report.row_count) cols=$($report.column_count)" -ForegroundColor Red
    exit 1
}
Write-Host "FAIL: no report for $name after 120s" -ForegroundColor Red
exit 1