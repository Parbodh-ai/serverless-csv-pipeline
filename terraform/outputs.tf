output "api_endpoint" {
  value = aws_apigatewayv2_api.api.api_endpoint
}

output "jobs_queue_url" {
  value = aws_sqs_queue.jobs.id
}

output "dlq_url" {
  value = aws_sqs_queue.dlq.id
}

output "admin_token" {
  value     = random_password.admin_token.result
  sensitive = true # terraform hides it unless you ask specifically
}

output "cognito_client_id" {
  value = aws_cognito_user_pool_client.app.id
}

output "test_user_password" {
  value     = random_password.test_user.result
  sensitive = true
}

output "vpc_id" {
  value = aws_vpc.main.id
}

output "private_subnet_ids" {
  value = [for s in aws_subnet.private : s.id]
}

output "ecr_repository_url" {
  value = aws_ecr_repository.dashboard.repository_url
}

output "ecs_cluster" {
  value = aws_ecs_cluster.main.name
}

output "alb_dns_name" {
  value = aws_lb.dashboard.dns_name
}

output "target_group_arn" {
  value = aws_lb_target_group.dashboard.arn
}

output "db_endpoint" {
  value = aws_db_instance.main.address
}

output "cdn_domain" {
  value = aws_cloudfront_distribution.frontend.domain_name
}

output "cdn_distribution_id" {
  value = aws_cloudfront_distribution.frontend.id
}

output "app_url" {
  value = local.custom_domain ? "https://${local.app_domain}" : "https://${aws_cloudfront_distribution.frontend.domain_name}"
}

output "name_servers" {
  value = one(aws_route53_zone.main[*].name_servers)
}

output "backup_role_arn" {
  value = aws_iam_role.backup.arn
}

output "reports_table_arn" {
  value = aws_dynamodb_table.reports.arn
}