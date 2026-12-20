# the FIRST thing to create on any real AWS account: a budget alarm

resource "aws_budgets_budget" "monthly" {
  name         = "csv-monthly"
  account_id   = data.aws_caller_identity.me.account_id
  budget_type  = "COST"
  limit_amount = "20"
  limit_unit   = "USD"
  time_unit    = "MONTHLY"

  # only count costs tagged as this project (works because of default_tags)
  cost_filter {
    name   = "TagKeyValue"
    values = ["user:Project$csv-pipeline"]
  }

  # email when we've actually spent 80% ($16)
  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 80
    threshold_type             = "PERCENTAGE"
    notification_type          = "ACTUAL"
    subscriber_email_addresses = [var.budget_email]
  }

  # email when AWS PREDICTS we'll pass $20 by month end - warns you early
  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 100
    threshold_type             = "PERCENTAGE"
    notification_type          = "FORECASTED"
    subscriber_email_addresses = [var.budget_email]
  }
}