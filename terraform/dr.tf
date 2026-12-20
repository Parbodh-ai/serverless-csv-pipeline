# disaster recovery: every upload is copied to a second region (us-west-2)

# KMS keys can't leave their region, so the DR region gets its own key
resource "aws_kms_key" "dr" {
  provider                = aws.dr
  description             = "encrypts the DR copy of uploads in us-west-2"
  enable_key_rotation     = true
  deletion_window_in_days = 7
}

resource "aws_s3_bucket" "uploads_dr" {
  provider      = aws.dr
  bucket        = "csv-uploads-dr${local.name_suffix}"
  force_destroy = true
}

# replication needs versioning on BOTH sides
resource "aws_s3_bucket_versioning" "uploads_dr" {
  provider = aws.dr
  bucket   = aws_s3_bucket.uploads_dr.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "uploads_dr" {
  provider = aws.dr
  bucket   = aws_s3_bucket.uploads_dr.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = aws_kms_key.dr.arn
    }
    bucket_key_enabled = true
  }
}

# the role S3 uses to copy objects across regions
resource "aws_iam_role" "replication" {
  name = "csv-s3-replication-role"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "s3.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy" "replication" {
  name = "csv-s3-replication"
  role = aws_iam_role.replication.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "ReadSourceConfig"
        Effect   = "Allow"
        Action   = ["s3:GetReplicationConfiguration", "s3:ListBucket"]
        Resource = aws_s3_bucket.uploads.arn
      },
      {
        Sid      = "ReadSourceObjects"
        Effect   = "Allow"
        Action   = ["s3:GetObjectVersionForReplication", "s3:GetObjectVersionAcl", "s3:GetObjectVersionTagging"]
        Resource = "${aws_s3_bucket.uploads.arn}/*"
      },
      {
        Sid      = "WriteDestination"
        Effect   = "Allow"
        Action   = ["s3:ReplicateObject", "s3:ReplicateTags"]
        Resource = "${aws_s3_bucket.uploads_dr.arn}/*"
      },
      {
        Sid      = "DecryptSource"
        Effect   = "Allow"
        Action   = "kms:Decrypt"
        Resource = aws_kms_key.data.arn
      },
      {
        Sid      = "EncryptDestination"
        Effect   = "Allow"
        Action   = ["kms:Encrypt", "kms:GenerateDataKey"]
        Resource = aws_kms_key.dr.arn
      }
    ]
  })
}

resource "aws_s3_bucket_replication_configuration" "uploads" {
  bucket = aws_s3_bucket.uploads.id
  role   = aws_iam_role.replication.arn

  rule {
    id     = "copy-to-dr-region"
    status = "Enabled"
    filter {}

    # a delete in the main region must NOT wipe the DR copy
    delete_marker_replication {
      status = "Disabled"
    }

    # our objects are KMS-encrypted: opt in to replicating them
    source_selection_criteria {
      sse_kms_encrypted_objects {
        status = "Enabled"
      }
    }

    destination {
      bucket        = aws_s3_bucket.uploads_dr.arn
      storage_class = "STANDARD_IA" # DR copy is rarely read -> cheaper storage
      encryption_configuration {
        replica_kms_key_id = aws_kms_key.dr.arn
      }
    }
  }

  depends_on = [
    aws_s3_bucket_versioning.this,
    aws_s3_bucket_versioning.uploads_dr,
  ]
}