data "aws_caller_identity" "me" {}

# our own encryption key (a "customer managed key")
resource "aws_kms_key" "data" {
  description             = "encrypts csv files, queue messages and reports"
  deletion_window_in_days = 7     # safety delay before a key can really be deleted
  enable_key_rotation     = true  # AWS rotates the key material every year

  # key policy = who can manage/use THIS key (separate from IAM policies)
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "AccountAdmin"
        Effect    = "Allow"
        Principal = { AWS = "arn:aws:iam::${data.aws_caller_identity.me.account_id}:root" }
        Action    = "kms:*"
        Resource  = "*"
      },
      {
        # S3 needs to use the key to send encrypted messages to our queue
        Sid       = "AllowS3ToEncryptQueueMessages"
        Effect    = "Allow"
        Principal = { Service = "s3.amazonaws.com" }
        Action    = ["kms:GenerateDataKey", "kms:Decrypt"]
        Resource  = "*"
      }
    ]
  })
}

resource "aws_kms_alias" "data" {
  name          = "alias/csv-data"
  target_key_id = aws_kms_key.data.key_id
}

# every new file in the bucket gets encrypted with our key automatically
resource "aws_s3_bucket_server_side_encryption_configuration" "uploads" {
  bucket = aws_s3_bucket.uploads.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = aws_kms_key.data.arn
    }
    bucket_key_enabled = true # fewer KMS calls = cheaper
  }
}