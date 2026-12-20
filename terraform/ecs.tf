# ---------- the kitchen ----------
resource "aws_ecs_cluster" "main" {
  name = "csv-cluster"
  setting {
    name  = "containerInsights" # extra CPU/memory metrics per task
    value = "enabled"
  }
}

resource "aws_cloudwatch_log_group" "dashboard" {
  name              = "/ecs/csv-dashboard"
  retention_in_days = 14
}

# ---------- role 1: EXECUTION role (what ECS needs to START the container) ----------
resource "aws_iam_role" "ecs_execution" {
  name = "csv-ecs-execution-role"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ecs-tasks.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy" "ecs_execution" {
  name = "csv-ecs-execution-permissions"
  role = aws_iam_role.ecs_execution.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      { Effect = "Allow", Action = ["ecr:GetAuthorizationToken"], Resource = "*" },
      { Effect = "Allow", Action = ["ecr:BatchCheckLayerAvailability", "ecr:GetDownloadUrlForLayer", "ecr:BatchGetImage"], Resource = aws_ecr_repository.dashboard.arn },
      { Effect = "Allow", Action = ["kms:Decrypt"], Resource = aws_kms_key.data.arn }, # ECR images are encrypted with our key
      { Effect = "Allow", Action = ["logs:CreateLogStream", "logs:PutLogEvents"], Resource = "${aws_cloudwatch_log_group.dashboard.arn}:*" }
    ]
  })
}

# ---------- role 2: TASK role (what OUR APP needs while running) ----------
resource "aws_iam_role" "dashboard_task" {
  name = "csv-dashboard-task-role"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ecs-tasks.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy" "dashboard_task" {
  name = "csv-dashboard-task-permissions"
  role = aws_iam_role.dashboard_task.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      { Effect = "Allow", Action = ["dynamodb:Scan"], Resource = aws_dynamodb_table.reports.arn }, # read-only!
      { Effect = "Allow", Action = ["kms:Decrypt"], Resource = aws_kms_key.data.arn },             # table is encrypted
      { Effect = "Allow", Action = ["secretsmanager:GetSecretValue"], Resource = aws_secretsmanager_secret.db.arn }
    ]
  })
}

# ---------- the recipe card ----------
resource "aws_ecs_task_definition" "dashboard" {
  family                   = "csv-dashboard"
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc" # each task gets its own network card in our subnet
  cpu                      = 256      # 0.25 vCPU
  memory                   = 512      # MB
  execution_role_arn       = aws_iam_role.ecs_execution.arn
  task_role_arn            = aws_iam_role.dashboard_task.arn

  container_definitions = jsonencode([{
    name         = "dashboard"
    image        = "${aws_ecr_repository.dashboard.repository_url}:${var.dashboard_image_tag}"
    essential    = true
    portMappings = [{ containerPort = 8000, protocol = "tcp" }]
    environment = [
      { name = "LOCAL_ENDPOINT", value = local.lambda_endpoint },
      { name = "TABLE_NAME", value = aws_dynamodb_table.reports.name },
      { name = "DB_SECRET_ID", value = aws_secretsmanager_secret.db.name }
    ]
    logConfiguration = {
      logDriver = "awslogs"
      options = {
        "awslogs-group"         = aws_cloudwatch_log_group.dashboard.name
        "awslogs-region"        = var.region
        "awslogs-stream-prefix" = "dashboard"
      }
    }
  }])
}

# ---------- door guard for the dashboard tasks ----------
resource "aws_security_group" "dashboard" {
  name        = "csv-dashboard-sg"
  description = "dashboard tasks: port 8000 only from inside the VPC (load balancer comes next step)"
  vpc_id      = aws_vpc.main.id

  ingress {
    description     = "app port ONLY from the load balancer"
    from_port       = 8000
    to_port         = 8000
    protocol        = "tcp"
    security_groups = [aws_security_group.alb.id] # a group, not IPs
  }

  egress {
    description = "HTTPS out to AWS services via endpoints"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    description = "postgres to the database"
    from_port   = 5432
    to_port     = 5432
    protocol    = "tcp"
    cidr_blocks = [var.vpc_cidr]
  }
}

# ---------- the manager: "always keep N copies running" ----------
resource "aws_ecs_service" "dashboard" {
  name            = "csv-dashboard"
  cluster         = aws_ecs_cluster.main.id
  task_definition = aws_ecs_task_definition.dashboard.arn
  desired_count   = var.dashboard_count
  launch_type     = "FARGATE"

  network_configuration {
    subnets          = [for s in aws_subnet.private : s.id] # private = not reachable from internet
    security_groups  = [aws_security_group.dashboard.id]
    assign_public_ip = false
  }

  load_balancer {
    target_group_arn = aws_lb_target_group.dashboard.arn
    container_name   = "dashboard"
    container_port   = 8000
  }

  # autoscaling changes desired_count at runtime - terraform must not fight it
  lifecycle {
    ignore_changes = [desired_count]
  }

  health_check_grace_period_seconds = 30 # give new tasks 30s to start before health checks count

  depends_on = [aws_lb_listener.http]
}