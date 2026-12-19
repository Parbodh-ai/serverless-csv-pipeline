# your SSH public key, uploaded to AWS
resource "aws_key_pair" "me" {
  key_name   = "csv-ec2-key"
  public_key = file(pathexpand(var.ssh_public_key_path))
}

# ---------- the server's badge (instance profile = IAM role for EC2) ----------
resource "aws_iam_role" "ec2" {
  name = "csv-ec2-role"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy" "ec2" {
  name = "csv-ec2-permissions"
  role = aws_iam_role.ec2.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      { Effect = "Allow", Action = ["s3:ListBucket"], Resource = aws_s3_bucket.uploads.arn } # tiny, read-only
    ]
  })
}

# EC2 can't use a role directly - it wears it through an "instance profile"
resource "aws_iam_instance_profile" "ec2" {
  name = "csv-ec2-profile"
  role = aws_iam_role.ec2.name
}

# ---------- door guard for the web servers ----------
resource "aws_security_group" "web" {
  name        = "csv-web-sg"
  description = "ssh from allowed cidr, web on 8080"
  vpc_id      = aws_vpc.main.id

  ingress {
    description = "SSH"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [var.ssh_allowed_cidr]
  }

  ingress {
    description = "web"
    from_port   = 8080
    to_port     = 8080
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    description = "all outbound (package installs etc.)"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

# ---------- the reusable recipe for a web server ----------
resource "aws_launch_template" "web" {
  name_prefix   = "csv-web-"
  image_id      = "ami-amazonlinux2023"
  instance_type = "t3.micro"
  key_name      = aws_key_pair.me.key_name

  iam_instance_profile {
    name = aws_iam_instance_profile.ec2.name
  }

  vpc_security_group_ids = [aws_security_group.web.id]

  # IMDSv2 only: blocks SSRF attacks that steal the server's credentials
  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }

  user_data = base64encode(file("${path.module}/user_data.sh"))

  tag_specifications {
    resource_type = "instance"
    tags          = { Name = "csv-web" }
  }
}

# ---------- one server built from the recipe ----------
resource "aws_instance" "web" {
  subnet_id                   = aws_subnet.public[var.azs[0]].id
  associate_public_ip_address = true

  launch_template {
    id      = aws_launch_template.web.id
    version = "$Latest"
  }

  tags = { Name = "csv-web-1" }
}