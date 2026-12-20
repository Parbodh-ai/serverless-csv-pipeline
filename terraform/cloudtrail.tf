# separate bucket just for audit logs (never mix logs with app data)
resource "aws_s3_bucket" "audit" {
  bucket        = "csv-audit-logs${local.name_suffix}"
  force_destroy = true
}

# allow the CloudTrail service to write log files into it
resource "aws_s3_bucket_policy" "audit" {
  bucket = aws_s3_bucket.audit.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "TrailCanCheckBucket"
        Effect    = "Allow"
        Principal = { Service = "cloudtrail.amazonaws.com" }
        Action    = "s3:GetBucketAcl"
        Resource  = aws_s3_bucket.audit.arn
      },
      {
        Sid       = "TrailCanWriteLogs"
        Effect    = "Allow"
        Principal = { Service = "cloudtrail.amazonaws.com" }
        Action    = "s3:PutObject"
        Resource  = "${aws_s3_bucket.audit.arn}/AWSLogs/${data.aws_caller_identity.me.account_id}/*"
        Condition = { StringEquals = { "s3:x-amz-acl" = "bucket-owner-full-control" } }
      }
    ]
  })
}

# the camera itself
resource "aws_cloudtrail" "main" {
  name                          = "csv-trail"
  s3_bucket_name                = aws_s3_bucket.audit.id
  include_global_service_events = true # IAM is global, we want those too
  enable_log_file_validation    = true # detects if anyone tampers with the logs

  event_selector {
    read_write_type           = "All"
    include_management_events = true # setup changes (policies, keys, buckets)

    # data events: also record file-level actions on the uploads bucket
    data_resource {
      type   = "AWS::S3::Object"
      values = ["${aws_s3_bucket.uploads.arn}/"]
    }
  }

  depends_on = [aws_s3_bucket_policy.audit]
}