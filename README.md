# Serverless CSV Pipeline (AWS + Terraform)

![ci](https://github.com/Parbodh-ai/serverless-csv-pipeline/actions/workflows/ci.yml/badge.svg)

I built this to actually learn AWS hands-on instead of just watching tutorials. You upload a CSV, it gets checked automatically in the background, and you can ask the API for a "data quality report" on it (row count, missing values, min/max/mean per column, etc).

Everything is written in Terraform and tested locally on [Floci](https://github.com/floci-io/floci), a free open-source AWS emulator, so I could build and break things without a cloud bill. CI rebuilds the whole thing from scratch on every push and runs an end-to-end test.

## How it works

```mermaid
flowchart TB
    U([User]) -->|"POST /upload"| APIGW["API Gateway"]
    APIGW --> API["csv-api Lambda"]
    API -->|"presigned upload link"| U
    U -->|"PUT file"| S3[("S3 uploads<br/>KMS encrypted")]
    S3 -->|"new file event"| Q["SQS csv-jobs"]
    Q --> P["csv-processor Lambda"]
    Q -.->|"fails 3 times"| DLQ["SQS DLQ"]
    P --> DB[("DynamoDB<br/>file_reports")]
    U -->|"GET /reports/file"| APIGW
    API --> DB
    DLQ --> AL["CloudWatch alarm"]
    AL --> SNS["SNS alerts"]
    EB["EventBridge<br/>nightly 2am UTC"] --> C["csv-cleanup Lambda"]
    C --> S3
    SM["Secrets Manager<br/>admin token"] -.-> API
```

1. You ask the API for an upload link. It gives back a presigned S3 URL that works for 5 min.
2. You upload straight to S3 with it (the file never goes through the API).
3. S3 drops a message in an SQS queue, the processor Lambda picks it up, reads the CSV and saves a report in DynamoDB.
4. If a file keeps failing (3 tries) it goes to a dead-letter queue instead of being lost, and an alarm fires.
5. You fetch the report with `GET /reports/{file}`.
6. Every night a cleanup Lambda deletes files older than 7 days.

## What's in it

| Area | Services | What I used it for |
|---|---|---|
| Storage | S3, DynamoDB | raw files / processed reports |
| Messaging | SQS + DLQ, SNS, EventBridge | job queue with retries, alerts, nightly schedule |
| Compute | Lambda (3 functions) | API, processing, cleanup |
| API | API Gateway (HTTP API) | upload + report endpoints |
| Security | IAM, KMS, Secrets Manager, Cognito, CloudTrail | least-privilege roles, encryption with my own key, admin token in a vault, login, audit log |
| Monitoring | CloudWatch alarms, log metric filter, dashboard | alert when DLQ isn't empty or the processor logs errors |
| IaC / CI | Terraform, GitHub Actions | whole stack as code, auto-tested on every push |

## Run it locally

You need: Docker Desktop, Terraform, AWS CLI v2, PowerShell.

```powershell
# 1. start floci (fake AWS) with IAM checks turned on
#    -p 8080:80 publishes the load balancer's listener so the dashboard is reachable at http://localhost:8080
docker run -d --name floci -p 4566:4566 -p 8080:80 `
  -v //var/run/docker.sock:/var/run/docker.sock `
  -e FLOCI_SERVICES_IAM_ENFORCEMENT_ENABLED=true `
  floci/floci:2.7.0

# 2. dummy creds (floci doesn't need real ones)
aws configure set aws_access_key_id test
aws configure set aws_secret_access_key test
aws configure set region us-east-1

# 3. build everything
cd terraform
terraform init
terraform apply -auto-approve
cd ..

# 4. end-to-end test
powershell -ExecutionPolicy Bypass -File .\test.ps1

# 5. dashboard: build the image, push it to ECR, then roll ECS
#    (Windows only: add "127.0.0.1 000000000000.dkr.ecr.us-east-1.localhost" to your hosts file first)
docker build -t csv-dashboard:v1 dashboard
$repo = terraform -chdir=terraform output -raw ecr_repository_url
aws --endpoint-url http://localhost:4566 ecr get-login-password | docker login --username AWS --password-stdin $repo.Split('/')[0]
docker tag csv-dashboard:v1 "${repo}:v1"
docker push "${repo}:v1"
aws --endpoint-url http://localhost:4566 ecs update-service --cluster csv-cluster --service csv-dashboard --force-new-deployment
# then open http://localhost:8080 and refresh: "served by container" switches between the 2 tasks
```

`test.ps1` gets an upload link, uploads `sample.csv`, waits for the report and checks the numbers are right. It exits 1 if anything's off so CI can catch it.

## CI (GitHub Actions)

On every push, `.github/workflows/ci.yml`:
1. scans the whole git history for leaked secrets (gitleaks)
2. checks Terraform formatting + validates it
3. lints the Python (ruff)
4. starts Floci on a fresh Linux runner, runs `terraform apply`, and runs the end-to-end test

## Things I tested on purpose (by breaking them)

- **Removed a DynamoDB permission** from the Lambda role → processing failed with `AccessDenied`, file went to the DLQ, fixed the policy in Terraform, redrove the DLQ and the report came back. Nothing lost.
- **Made a read-only "intern" user** → could list and download files, couldn't delete or touch DynamoDB.
- **KMS second lock** → the intern had `s3:GetObject` but still couldn't open new encrypted files without `kms:Decrypt`.
- **Uploaded a broken CSV** → retried 3x, landed in DLQ, both alarms fired and the alert reached SNS.
- **CloudTrail** → deleted files two ways (through the app and by hand) and used the trail logs to see who did each one.

## Honest notes / emulator limits

Floci is great for learning but it's not real AWS, so some things I could only partly test:
- **Cognito JWT authorizer**: login works and fake/missing tokens are rejected, but Floci also rejects valid tokens, so auth is behind a variable (`enable_api_auth`, off locally). Also the token issuer URL is different on Floci, so that's a variable too (`cognito_issuer_base`).
- **Lambda `Errors` metric** isn't published by Floci, so I alarm on a log metric filter (counts `ERROR` lines) instead. That actually works on real AWS too.
- Real networking, real costs and real KMS/IAM edge cases still need a real AWS deploy to fully prove.

## Running on real AWS

Remove the `endpoints` block + fake keys in `providers.tf`, then:

```powershell
terraform apply `
  -var="enable_api_auth=true" `
  -var="cognito_issuer_base=https://cognito-idp.us-east-1.amazonaws.com" `
  -var="alert_email=you@example.com" `
  -var="lambda_endpoint="
```

Set an AWS Budget alert first, and `terraform destroy` when done.

## What's next

- [ ] VPC networking (public/private subnets, security groups, VPC endpoints)
- [ ] Containerized dashboard on ECS Fargate + RDS
- [ ] Remote Terraform state (S3 + locking) and OIDC for CI → real AWS
- [ ] One-time real AWS deploy with screenshots
