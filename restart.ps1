# restart.ps1 - bring floci back after a laptop sleep/restart
# floci keeps everything in memory, so after a restart AWS resources are gone,
# but some side containers survive. this cleans up so terraform can rebuild cleanly.
$ep = "http://localhost:4566"

Write-Host "1. starting floci..."
docker start floci | Out-Null
do {
    Start-Sleep -Seconds 2
    $status = docker inspect -f '{{.State.Health.Status}}' floci
    Write-Host "   floci: $status"
} while ($status -ne "healthy")

Write-Host "2. removing leftover containers from the old session (keeping the ECR registry)..."
docker ps -a --filter "name=floci-aws-" --format "{{.Names}}" |
    Where-Object { $_ -ne "floci-aws-ecr-registry" } |
    ForEach-Object { docker rm -f $_ | Out-Null; Write-Host "   removed $_" }

Write-Host "   waiting 15s - floci restores the old ECR repo a moment after starting..."
Start-Sleep -Seconds 15
Write-Host "3. deleting the leftover ECR repo (it survives restarts with the wrong encryption)..."
aws --endpoint-url $ep ecr delete-repository --repository-name csv-dashboard --force --query "repository.repositoryName" --output text 2>$null
if ($LASTEXITCODE -ne 0) { Write-Host "   (no leftover repo - fine)" }

Write-Host "done. next: cd terraform; terraform plan; terraform apply; then push the dashboard image"