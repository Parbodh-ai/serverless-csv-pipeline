# private warehouse for our container images
resource "aws_ecr_repository" "dashboard" {
  name                 = "csv-dashboard"
  image_tag_mutability = "IMMUTABLE" # v1 always means the same image, can't be overwritten
  force_delete         = true        # lets terraform destroy it even with images inside (practice only)

  image_scanning_configuration {
    scan_on_push = true # check for known security holes on every upload
  }

  encryption_configuration {
    encryption_type = "KMS"
    kms_key         = aws_kms_key.data.arn
  }
}

# auto-clean: keep only the 10 newest images
resource "aws_ecr_lifecycle_policy" "dashboard" {
  repository = aws_ecr_repository.dashboard.name
  policy = jsonencode({
    rules = [{
      rulePriority = 1
      description  = "keep last 10 images"
      selection = {
        tagStatus   = "any"
        countType   = "imageCountMoreThan"
        countNumber = 10
      }
      action = { type = "expire" }
    }]
  })
}