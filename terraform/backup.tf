# S3 versioning = every overwrite/delete keeps the old copy (an undo button)

locals {
  versioned_buckets = {
    uploads  = aws_s3_bucket.uploads.id  # protects customer data
    frontend = aws_s3_bucket.frontend.id # lets us roll back a bad website release
  }
}

resource "aws_s3_bucket_versioning" "this" {
  for_each = local.versioned_buckets
  bucket   = each.value

  versioning_configuration {
    status = "Enabled"
  }
}

# old versions cost money forever unless we expire them
resource "aws_s3_bucket_lifecycle_configuration" "this" {
  for_each = local.versioned_buckets
  bucket   = each.value

  rule {
    id     = "expire-old-versions"
    status = "Enabled"
    filter {}

    noncurrent_version_expiration {
      noncurrent_days = 30 # keep old versions for 30 days, then delete
    }

    abort_incomplete_multipart_upload {
      days_after_initiation = 7 # half-finished big uploads also cost money
    }
  }

  depends_on = [aws_s3_bucket_versioning.this]
}