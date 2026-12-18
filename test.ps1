# end-to-end test: get upload link -> upload -> wait -> fetch report
$name = "test-$(Get-Date -Format HHmmss).csv"
$api  = terraform -chdir="$PSScriptRoot\terraform" output -raw api_endpoint

Write-Host "1. asking API for upload link for $name"
$res = Invoke-RestMethod -Method Post -Uri "$api/upload" -ContentType "application/json" -Body "{`"file_name`":`"$name`"}"

Write-Host "2. uploading sample.csv"
Invoke-WebRequest -Uri $res.upload_url -Method Put -InFile "$PSScriptRoot\sample.csv" -UseBasicParsing | Out-Null

Write-Host "3. waiting 20s for processing..."
Start-Sleep -Seconds 20

Write-Host "4. fetching report"
try {
    $report = Invoke-RestMethod -Uri "$api/reports/$name"
    Write-Host "PASS: $($report.row_count) rows, $($report.column_count) columns" -ForegroundColor Green
} catch {
    Write-Host "FAIL: $($_.ErrorDetails.Message)" -ForegroundColor Red
}