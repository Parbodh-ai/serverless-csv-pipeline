# ---------- storage ----------
resource "aws_s3_bucket" "uploads" {
  tags          = { Backup = "daily" }
  bucket        = "uploads${local.name_suffix}"
  force_destroy = true # lets terraform delete it even if it has files
}

resource "aws_dynamodb_table" "reports" {
  tags         = { Backup = "daily" }
  name         = "file_reports"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "file_name"

  attribute {
    name = "file_name"
    type = "S"
  }
  server_side_encryption {
    enabled     = true
    kms_key_arn = aws_kms_key.data.arn
  }
  point_in_time_recovery {
    enabled = true # can rewind the table to any second in the last 35 days
  }
}

# ---------- queues ----------
resource "aws_sqs_queue" "dlq" {
  name              = "csv-jobs-dlq"
  kms_master_key_id = aws_kms_key.data.id
}

resource "aws_sqs_queue" "jobs" {
  name                       = "csv-jobs"
  kms_master_key_id          = aws_kms_key.data.id
  visibility_timeout_seconds = 30 # must be >= lambda timeout
  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.dlq.arn
    maxReceiveCount     = var.max_retries
  })
}

# real AWS needs this: allow S3 to drop messages in the queue
resource "aws_sqs_queue_policy" "allow_s3" {
  queue_url = aws_sqs_queue.jobs.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "s3.amazonaws.com" }
      Action    = "sqs:SendMessage"
      Resource  = aws_sqs_queue.jobs.arn
      Condition = { ArnEquals = { "aws:SourceArn" = aws_s3_bucket.uploads.arn } }
    }]
  })
}

resource "aws_s3_bucket_notification" "to_queue" {
  bucket = aws_s3_bucket.uploads.id
  queue {
    queue_arn = aws_sqs_queue.jobs.arn
    events    = ["s3:ObjectCreated:*"]
  }
  depends_on = [aws_sqs_queue_policy.allow_s3]
}

# ---------- permissions (IAM) ----------
# one role both lambdas use, with only the permissions they need
resource "aws_iam_role" "lambda_role" {
  name = "csv-lambda-role"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy" "lambda_permissions" {
  name = "csv-lambda-permissions"
  role = aws_iam_role.lambda_role.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      { Effect = "Allow", Action = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"], Resource = "${aws_s3_bucket.uploads.arn}/*" },
      { Effect = "Allow", Action = ["dynamodb:PutItem", "dynamodb:GetItem", "dynamodb:DeleteItem"], Resource = aws_dynamodb_table.reports.arn },
      { Effect = "Allow", Action = ["sqs:ReceiveMessage", "sqs:DeleteMessage", "sqs:GetQueueAttributes"], Resource = aws_sqs_queue.jobs.arn },
      { Effect = "Allow", Action = ["logs:CreateLogGroup", "logs:CreateLogStream", "logs:PutLogEvents"], Resource = "*" },
      { Effect = "Allow", Action = ["kms:Decrypt", "kms:Encrypt", "kms:GenerateDataKey"], Resource = aws_kms_key.data.arn },
      { Effect = "Allow", Action = ["secretsmanager:GetSecretValue"], Resource = aws_secretsmanager_secret.admin.arn },
      { Effect = "Allow", Action = ["ec2:CreateNetworkInterface", "ec2:DescribeNetworkInterfaces", "ec2:DeleteNetworkInterface", "ec2:AssignPrivateIpAddresses", "ec2:UnassignPrivateIpAddresses"], Resource = "*" }
    ]
  })
}

# ---------- lambdas ----------
# terraform zips the python files itself, no more Compress-Archive
data "archive_file" "processor_zip" {
  type        = "zip"
  source_file = "${path.module}/../lambda_function.py"
  output_path = "${path.module}/build/processor.zip"
}

data "archive_file" "api_zip" {
  type        = "zip"
  source_file = "${path.module}/../api_function.py"
  output_path = "${path.module}/build/api.zip"
}

resource "aws_lambda_function" "processor" {
  function_name    = "csv-processor"
  runtime          = "python3.12"
  handler          = "lambda_function.lambda_handler"
  role             = aws_iam_role.lambda_role.arn
  filename         = data.archive_file.processor_zip.output_path
  source_code_hash = data.archive_file.processor_zip.output_base64sha256 # redeploys when code changes
  timeout          = 30

  environment {
    variables = { LOCAL_ENDPOINT = local.lambda_endpoint }
  }
  # run inside the private subnets, behind the lambda security group
  vpc_config {
    subnet_ids         = [for s in aws_subnet.private : s.id]
    security_group_ids = [aws_security_group.lambda.id]
  }
}

resource "aws_lambda_function" "api" {
  function_name    = "csv-api"
  runtime          = "python3.12"
  handler          = "api_function.lambda_handler"
  role             = aws_iam_role.lambda_role.arn
  filename         = data.archive_file.api_zip.output_path
  source_code_hash = data.archive_file.api_zip.output_base64sha256
  timeout          = 15

  environment {
    variables = {
      LOCAL_ENDPOINT  = local.lambda_endpoint
      PUBLIC_ENDPOINT = local.public_endpoint
      BUCKET          = aws_s3_bucket.uploads.bucket
      ADMIN_SECRET_ID = aws_secretsmanager_secret.admin.name # the NAME, never the value
    }
  }
}
# queue -> processor lambda
resource "aws_lambda_event_source_mapping" "jobs_to_processor" {
  event_source_arn = aws_sqs_queue.jobs.arn
  function_name    = aws_lambda_function.processor.arn
  batch_size       = 5
}
