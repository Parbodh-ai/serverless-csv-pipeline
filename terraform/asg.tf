# "cattle, not pets": keep N identical servers, replace any that die
resource "aws_autoscaling_group" "web" {
  name                = "csv-web-asg"
  min_size            = 2
  max_size            = 4
  desired_capacity    = 2
  vpc_zone_identifier = [for s in aws_subnet.private : s.id] # private, spread over 2 AZs

  # new servers join the load balancer automatically
  target_group_arns = [aws_lb_target_group.web.arn]

  # replace servers the load balancer says are unhealthy (not just ones that crashed)
  health_check_type         = "ELB"
  health_check_grace_period = 60

  launch_template {
    id      = aws_launch_template.web.id
    version = aws_launch_template.web.latest_version
  }

  tag {
    key                 = "Name"
    value               = "csv-web-asg"
    propagate_at_launch = true
  }
}