# what can be scaled, and the limits
resource "aws_appautoscaling_target" "dashboard" {
  service_namespace  = "ecs"
  resource_id        = "service/${aws_ecs_cluster.main.name}/${aws_ecs_service.dashboard.name}"
  scalable_dimension = "ecs:service:DesiredCount"
  min_capacity       = var.dashboard_min
  max_capacity       = var.dashboard_max
}

# the thermostat: keep average CPU around 60%
resource "aws_appautoscaling_policy" "cpu" {
  name               = "csv-dashboard-cpu-target"
  policy_type        = "TargetTrackingScaling"
  service_namespace  = aws_appautoscaling_target.dashboard.service_namespace
  resource_id        = aws_appautoscaling_target.dashboard.resource_id
  scalable_dimension = aws_appautoscaling_target.dashboard.scalable_dimension

  target_tracking_scaling_policy_configuration {
    predefined_metric_specification {
      predefined_metric_type = "ECSServiceAverageCPUUtilization"
    }
    target_value       = 60
    scale_out_cooldown = 60  # scale OUT fast
    scale_in_cooldown  = 120 # scale IN slowly (avoid flip-flopping)
  }
}