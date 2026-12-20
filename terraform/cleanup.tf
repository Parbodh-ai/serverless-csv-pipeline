data "archive_file" "cleanup_zip" {
  type        = "zip"
  source_file = "${path.module}/../cleanup_function.py"
  output_path = "${path.module}/build/cleanup.zip"
}

# its OWN role, with only what cleanup needs (least privilege)
resource "aws_iam_role" "cleanup_role" {
  name = "csv-cleanup-role"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy" "cleanup_permissions" {
  name = "csv-cleanup-permissions"
  role = aws_iam_role.cleanup_role.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      { Effect = "Allow", Action = ["s3:ListBucket"], Resource = aws_s3_bucket.uploads.arn },
      { Effect = "Allow", Action = ["s3:DeleteObject"], Resource = "${aws_s3_bucket.uploads.arn}/*" },
      { Effect = "Allow", Action = ["dynamodb:DeleteItem"], Resource = aws_dynamodb_table.reports.arn },
      { Effect = "Allow", Action = ["logs:CreateLogGroup", "logs:CreateLogStream", "logs:PutLogEvents"], Resource = "*" }
    ]
  })
}

resource "aws_lambda_function" "cleanup" {
  function_name    = "csv-cleanup"
  runtime          = "python3.12"
  handler          = "cleanup_function.lambda_handler"
  role             = aws_iam_role.cleanup_role.arn
  filename         = data.archive_file.cleanup_zip.output_path
  source_code_hash = data.archive_file.cleanup_zip.output_base64sha256
  timeout          = 60

  environment {
    variables = {
      LOCAL_ENDPOINT = local.lambda_endpoint
      BUCKET         = aws_s3_bucket.uploads.id
      MAX_AGE_HOURS  = var.cleanup_max_age_hours
    }
  }
}

resource "aws_cloudwatch_log_group" "cleanup" {
  name              = "/aws/lambda/${aws_lambda_function.cleanup.function_name}"
  retention_in_days = 14
}

# ---------- the alarm clock ----------
resource "aws_cloudwatch_event_rule" "nightly_cleanup" {
  name                = "csv-nightly-cleanup"
  description         = "deletes old uploads + reports"
  schedule_expression = var.cleanup_schedule
}

resource "aws_cloudwatch_event_target" "cleanup" {
  rule = aws_cloudwatch_event_rule.nightly_cleanup.name
  arn  = aws_lambda_function.cleanup.arn
}

# allow EventBridge to wake up the cleanup worker
resource "aws_lambda_permission" "events" {
  statement_id  = "eventbridge-invoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.cleanup.function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.nightly_cleanup.arn
}