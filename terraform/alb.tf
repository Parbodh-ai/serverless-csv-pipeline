# ---------- reception desk's door guard: open to the internet on port 80 ----------
resource "aws_security_group" "alb" {
  name        = "csv-alb-sg"
  description = "load balancer: HTTP from anywhere, talks only to tasks on 8000"
  vpc_id      = aws_vpc.main.id

  ingress {
    description = "HTTP from the internet"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    description = "forward to dashboard tasks inside the VPC"
    from_port   = 8000
    to_port     = 8000
    protocol    = "tcp"
    cidr_blocks = [var.vpc_cidr]
  }

  egress {
    description = "forward to EC2 web servers inside the VPC"
    from_port   = 8080
    to_port     = 8080
    protocol    = "tcp"
    cidr_blocks = [var.vpc_cidr]
  }
}

# ---------- the reception desk, in the PUBLIC subnets ----------
resource "aws_lb" "dashboard" {
  name               = "csv-dashboard-alb"
  internal           = false # internet-facing
  load_balancer_type = "application"
  subnets            = [for s in aws_subnet.public : s.id] # public, across 2 AZs
  security_groups    = [aws_security_group.alb.id]
}

# ---------- the list of copies reception can send visitors to ----------
resource "aws_lb_target_group" "dashboard" {
  name                 = "csv-dashboard-tg"
  port                 = 8000
  protocol             = "HTTP"
  target_type          = "ip" # Fargate tasks register by their private IP
  vpc_id               = aws_vpc.main.id
  deregistration_delay = 30 # when a task is stopped, let in-flight requests finish for 30s

  health_check {
    path                = "/health"
    matcher             = "200"
    interval            = 15
    healthy_threshold   = 2 # 2 good checks in a row = healthy
    unhealthy_threshold = 3 # 3 bad checks in a row = taken out of rotation
  }
}

# ---------- reception listens on port 80 and forwards to the target group ----------
resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.dashboard.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.dashboard.arn
  }
}

# list of EC2 servers reception can send /ec2/ visitors to
resource "aws_lb_target_group" "web" {
  name                 = "csv-web-tg"
  port                 = 8080
  protocol             = "HTTP"
  target_type          = "instance" # EC2 registers by instance ID (Fargate used "ip")
  vpc_id               = aws_vpc.main.id
  deregistration_delay = 30

  health_check {
    path                = "/ec2/"
    matcher             = "200"
    interval            = 15
    healthy_threshold   = 2
    unhealthy_threshold = 3
  }
}

# path-based routing: /ec2 and /ec2/* go to the EC2 servers, everything else to ECS
resource "aws_lb_listener_rule" "ec2" {
  listener_arn = aws_lb_listener.http.arn
  priority     = 10

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.web.arn
  }

  condition {
    path_pattern {
      values = ["/ec2", "/ec2/*"]
    }
  }
}