# AWS Backup: one central plan. anything tagged Backup=daily gets backed up nightly.

resource "aws_backup_vault" "main" {
  name          = "csv-vault"
  kms_key_arn   = aws_kms_key.data.arn # backups encrypted with our own key
  force_destroy = true                 # lab only. never in production
}

# ransomware protection: nobody can delete a backup younger than 7 days
# (no changeable_for_days = governance mode, can still be removed by an admin.
#  compliance mode is PERMANENT, even AWS can't undo it - never set it casually)
resource "aws_backup_vault_lock_configuration" "main" {
  backup_vault_name  = aws_backup_vault.main.name
  min_retention_days = 7
  max_retention_days = 35
}

resource "aws_backup_plan" "daily" {
  name = "csv-daily"

  rule {
    rule_name         = "nightly"
    target_vault_name = aws_backup_vault.main.name
    schedule          = "cron(0 21 * * ? *)" # 21:00 UTC = 2:30am India time, quiet hours
    start_window      = 60                   # minutes allowed to start
    completion_window = 180                  # minutes allowed to finish

    lifecycle {
      delete_after = 35 # keep each nightly copy for 35 days
    }

    recovery_point_tags = {
      CreatedBy = "aws-backup"
    }
  }
}

# the role AWS Backup uses to read our resources and write the backups
resource "aws_iam_role" "backup" {
  name = "csv-backup-role"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "backup.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy_attachment" "backup" {
  role       = aws_iam_role.backup.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSBackupServiceRolePolicyForBackup"
}

resource "aws_iam_role_policy_attachment" "restore" {
  role       = aws_iam_role.backup.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSBackupServiceRolePolicyForRestores"
}

# WHAT gets backed up: anything with the sticker Backup=daily
resource "aws_backup_selection" "tagged" {
  name         = "tagged-daily"
  plan_id      = aws_backup_plan.daily.id
  iam_role_arn = aws_iam_role.backup.arn

  selection_tag {
    type  = "STRINGEQUALS"
    key   = "Backup"
    value = "daily"
  }
}