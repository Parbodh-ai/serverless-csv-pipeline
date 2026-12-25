# Serverless CSV Pipeline (AWS + Terraform)

![ci](https://github.com/Parbodh-ai/serverless-csv-pipeline/actions/workflows/ci.yml/badge.svg)

I built this to actually learn AWS hands-on instead of just watching tutorials. You upload a CSV, it gets checked automatically in the background, and you can ask the API for a "data quality report" on it (row count, missing values, min/max/mean per column, etc).

Everything is written in Terraform. I built and broke it locally first on [Floci](https://github.com/floci-io/floci), a free open-source AWS emulator, then **deployed the same code to a real AWS account**, tested it there, and destroyed it again. One variable (`target = floci | aws`) switches between the two.

## Highlights

| What | Proof |
|---|---|
| **Same Terraform runs locally and on real AWS** | `target` switch + separate workspaces; `allowed_account_ids` stops it ever applying to the wrong account |
| **Nothing gets lost when processing fails** | broken file retried 3x, moved to a dead-letter queue, CloudWatch alarm went to ALARM and the alert reached SNS (on real AWS too) |
| **Private by default** | Lambdas, ECS tasks and RDS in private subnets; AWS access through VPC endpoints instead of a NAT gateway (saves ~$32/month) |
| **Edge security that actually blocks things** | on real AWS, WAF returned 403 for log4j and XSS test payloads; CloudFront served cache hits and redirected HTTP to HTTPS (301) |
| **Only logged-in users get in** | Cognito JWT on the API: 401 without a token, works with a valid one (proven on real AWS) |
| **Backups and DR that were actually tested** | a real AWS Backup job completed (vault lock on), S3 replication completed to a cheaper STANDARD_IA bucket |
| **CI on every push** | secret scan, Terraform fmt/validate, Python lint, then a full deploy to Floci + end-to-end test |

## How it works (the data flow)

```mermaid
flowchart TB
    U([User]) -->|"POST /upload"| APIGW["API Gateway<br/>+ Cognito JWT"]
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
    EB["EventBridge<br/>nightly"] --> C["csv-cleanup Lambda"]
    C --> S3
    SM["Secrets Manager"] -.-> API
```

1. You ask the API for an upload link. It gives back a presigned S3 URL that works for 5 min (only if you're logged in through Cognito).
2. You upload straight to S3 with it (the file never goes through the API, and you never get AWS keys).
3. S3 drops a message in an SQS queue, the processor Lambda picks it up, reads the CSV and saves a report in DynamoDB.
4. If a file keeps failing (3 tries) it goes to a dead-letter queue instead of being lost, and an alarm fires.
5. You fetch the report with `GET /reports/{file}`.
6. Every night a cleanup Lambda deletes old files.

## The platform around it (network, containers, edge, backups)

```mermaid
flowchart TB
    user([User]) -->|HTTPS| CF["CloudFront<br/>+ WAF"]
    CF -->|"origin access control"| FE[("S3 frontend<br/>private bucket")]
    user --> ALB["Application Load Balancer<br/>public subnets, 2 AZs"]
    subgraph VPC["VPC, private subnets in 2 AZs"]
        ECS["ECS Fargate dashboard<br/>2-6 tasks, CPU autoscaling"]
        EC2["EC2 Auto Scaling group<br/>2-4 instances"]
        RDS[("RDS Postgres 16")]
        L["VPC Lambdas"]
        EP["VPC endpoints<br/>S3, DynamoDB, SQS, KMS,<br/>Secrets Manager, Logs, ECR"]
    end
    ALB --> ECS
    ALB -->|"/ec2"| EC2
    ECS --> RDS
    ECS -.-> EP
    L -.-> EP
    BK["AWS Backup<br/>nightly, vault lock<br/>RDS + DynamoDB"] -.-> RDS
    S3U[("S3 uploads")] -->|"replication"| DR[("DR bucket<br/>STANDARD_IA")]
```

## What's in it

| Area | Services | What I used it for |
|---|---|---|
| Storage | S3, DynamoDB, RDS Postgres | raw files, processed reports, dashboard data |
| Messaging | SQS + DLQ, SNS, EventBridge | job queue with retries, alerts, nightly schedule |
| Compute | Lambda (3 functions), ECS Fargate, EC2 Auto Scaling | API/processing/cleanup, containerized dashboard, VM tier |
| Networking | VPC (public/private subnets, 2 AZs), ALB, VPC endpoints, CloudFront, Route 53 + ACM (optional) | private compute, load balancing, no NAT bill, global edge |
| API | API Gateway (HTTP API) | upload + report endpoints |
| Security | IAM, KMS, Secrets Manager, Cognito, WAF, CloudTrail | least-privilege roles, my own encryption key, secrets in a vault, login, managed WAF rules, audit log |
| Containers | ECR (with image scanning), ECS | private registry, vulnerability scan on push |
| Resilience | AWS Backup (vault lock), S3 versioning + replication, DynamoDB PITR | backups that can't be quietly deleted, a DR copy |
| Monitoring + cost | CloudWatch alarms, log metric filter, dashboard, AWS Budgets | alerts on DLQ/errors, a $20 budget with 80% / 100% emails |
| IaC / CI | Terraform, GitHub Actions | whole stack as code, auto-tested on every push |

## Run it locally (Floci)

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

# 3. build everything (default workspace = floci)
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

`test.ps1` gets an upload link, uploads `sample.csv`, waits for the report and checks the numbers are right. It exits 1 if anything's off so CI can catch it. If `API_TOKEN` is set, it sends it as a Cognito bearer token.

## Running on real AWS

Same code, different target. Real values go in a `real.tfvars` file that is gitignored (never committed):

```hcl
target                   = "aws"
aws_profile              = "your-profile"
aws_account_id           = "123456789012"   # apply is refused for any other account
region                   = "ap-southeast-2"
azs                      = ["ap-southeast-2a", "ap-southeast-2b"]
enable_api_auth          = true
db_backup_retention_days = 1
```

```powershell
cd terraform
terraform workspace new aws        # separate state from the floci one
terraform plan -var-file=real.tfvars -out=real.tfplan   # read the plan first
terraform apply real.tfplan
# ... test ...
terraform destroy -var-file=real.tfvars
```

Set an AWS Budget first, and destroy when you're done.

## Things I tested on purpose (by breaking them)

- **Removed a DynamoDB permission** from the Lambda role → processing failed with `AccessDenied`, file went to the DLQ, fixed the policy in Terraform, redrove the DLQ and the report came back. Nothing lost.
- **Made a read-only "intern" user** → could list and download files, couldn't delete or touch DynamoDB.
- **KMS second lock** → the intern had `s3:GetObject` but still couldn't open new encrypted files without `kms:Decrypt`.
- **Uploaded a broken CSV** → retried 3x, landed in DLQ, both alarms fired and the alert reached SNS.
- **CloudTrail** → deleted files two ways (through the app and by hand) and used the trail logs to see who did each one.

## What broke on the real AWS deploy (and how I fixed it)

The emulator was great, but real AWS found things it couldn't:

1. **The account only allows one region.** An organization policy (SCP) blocked everything outside `ap-southeast-2`. I mapped which region worked and moved there. It also meant true cross-region DR wasn't possible, so replication went to a second bucket in the same region.
2. **Free-plan limits.** RDS backup retention is capped, so it became a variable (`db_backup_retention_days`). The public SSM parameter for the latest AMI was blocked, so I switched to an EC2 `aws_ami` lookup.
3. **CloudFront needed account verification.** I opened an AWS Support case, got the account verified, and then the distribution deployed.
4. **ECS tasks couldn't pull their image** (`i/o timeout` to ECR). The VPC endpoint security group only allowed the Lambda security group. I added the dashboard tasks' security group and the pulls worked. This was a good lesson in how security groups reference each other.
5. **WAF for CloudFront must live in us-east-1.** I added a second provider alias (`edge`) just for the WAF and certificate.
6. **ECR scan results seemed missing.** The scan results sit on the amd64 image inside the multi-arch image index, not on the index itself. Once I looked there: 2 CRITICAL (perl) and 5 HIGH (util-linux) findings in the base image.
7. **`terraform destroy` got stuck** on leftover network interfaces that the VPC Lambdas had created. I found and deleted them, then the destroy finished and the account was left clean.

## Honest notes / emulator limits

- **Cognito JWT authorizer:** on Floci, valid tokens are also rejected, so auth is behind a variable (`enable_api_auth`, off locally). On real AWS it works properly: 401 without a token, success with one.
- **Lambda `Errors` metric** isn't published by Floci, so locally I alarm on a log metric filter (counts `ERROR` lines). On real AWS the real `Errors` metric and the DLQ alarm both fired.
- **Route 53 + ACM** are switched off on real AWS because I don't own a domain for this (the `enable_custom_domain` variable).

## CI (GitHub Actions)

On every push, `.github/workflows/ci.yml`:
1. scans the whole git history for leaked secrets (gitleaks)
2. checks Terraform formatting + validates it
3. lints the Python (ruff)
4. starts Floci on a fresh Linux runner, runs `terraform apply`, and runs the end-to-end test

## What's next

- [x] VPC networking (public/private subnets, security groups, VPC endpoints)
- [x] Containerized dashboard on ECS Fargate + RDS
- [x] One-time real AWS deploy, tested and destroyed
- [ ] Remote Terraform state (S3 + locking) and OIDC for CI → real AWS (no long-lived keys)
- [ ] Fix the base-image vulnerabilities ECR found and fail CI on critical ones
