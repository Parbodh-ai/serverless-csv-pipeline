# ---------- the loudspeaker ----------
resource "aws_sns_topic" "alerts" {
  name = "csv-alerts"
}

# local stand-in for an email inbox: alerts land in this queue so we can read them
resource "aws_sqs_queue" "alert_inbox" {
  name = "csv-alert-inbox"
}

resource "aws_sqs_queue_policy" "alert_inbox" {
  queue_url = aws_sqs_queue.alert_inbox.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "sns.amazonaws.com" }
      Action    = "sqs:SendMessage"
      Resource  = aws_sqs_queue.alert_inbox.arn
      Condition = { ArnEquals = { "aws:SourceArn" = aws_sns_topic.alerts.arn } }
    }]
  })
}

resource "aws_sns_topic_subscription" "inbox" {
  topic_arn = aws_sns_topic.alerts.arn
  protocol  = "sqs"
  endpoint  = aws_sqs_queue.alert_inbox.arn
}

# real email subscription, only created if an email is set (count = 0 means "skip")
resource "aws_sns_topic_subscription" "email" {
  count     = var.alert_email == "" ? 0 : 1
  topic_arn = aws_sns_topic.alerts.arn
  protocol  = "email"
  endpoint  = var.alert_email
}

# ---------- the smoke detectors ----------
# alarm 1: something landed in the DLQ = a file failed for good
resource "aws_cloudwatch_metric_alarm" "dlq_not_empty" {
  alarm_name          = "csv-dlq-has-messages"
  alarm_description   = "A file failed 3 times and landed in the DLQ. Check processor logs."
  namespace           = "AWS/SQS"
  metric_name         = "ApproximateNumberOfMessagesVisible"
  dimensions          = { QueueName = aws_sqs_queue.dlq.name }
  statistic           = "Maximum"
  period              = 60
  evaluation_periods  = 1
  threshold           = 0
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"             # no data = assume fine
  alarm_actions       = [aws_sns_topic.alerts.arn] # shout when it goes bad
  ok_actions          = [aws_sns_topic.alerts.arn] # shout when it recovers
}

# alarm 2: count "ERROR" lines in the processor logs (floci doesn't publish AWS/Lambda Errors)

# manage the processor's log group in code, so it exists on a fresh build
# and so we control how long logs are kept (logs cost money!)
resource "aws_cloudwatch_log_group" "processor" {
  name              = "/aws/lambda/${aws_lambda_function.processor.function_name}"
  retention_in_days = 14
}

# scan the logs for "ERROR" and count them as a metric
resource "aws_cloudwatch_log_metric_filter" "processor_errors" {
  name           = "csv-processor-error-lines"
  log_group_name = aws_cloudwatch_log_group.processor.name
  pattern        = "ERROR"

  metric_transformation {
    name          = "ProcessorErrorLines"
    namespace     = "CsvPipeline" # our own namespace, not AWS's
    value         = "1"
    default_value = "0"
  }
}

resource "aws_cloudwatch_metric_alarm" "processor_errors" {
  alarm_name          = "csv-processor-errors"
  alarm_description   = "csv-processor lambda is logging errors"
  namespace           = "CsvPipeline"
  metric_name         = "ProcessorErrorLines"
  statistic           = "Sum"
  period              = 60
  evaluation_periods  = 1
  threshold           = 0
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.alerts.arn]
  ok_actions          = [aws_sns_topic.alerts.arn]
}

# ---------- the control room screen ----------
resource "aws_cloudwatch_dashboard" "main" {
  dashboard_name = "csv-pipeline"
  dashboard_body = jsonencode({
    widgets = [
      {
        type = "metric", x = 0, y = 0, width = 12, height = 6
        properties = {
          title  = "Processor: runs, errors"
          region = var.region
          metrics = [
            ["AWS/Lambda", "Invocations", "FunctionName", aws_lambda_function.processor.function_name],
            ["AWS/Lambda", "Errors", "FunctionName", aws_lambda_function.processor.function_name]
          ]
          stat = "Sum", period = 60
        }
      },
      {
        type = "metric", x = 12, y = 0, width = 12, height = 6
        properties = {
          title  = "Queues: waiting jobs + failed jobs"
          region = var.region
          metrics = [
            ["AWS/SQS", "ApproximateNumberOfMessagesVisible", "QueueName", aws_sqs_queue.jobs.name],
            ["AWS/SQS", "ApproximateNumberOfMessagesVisible", "QueueName", aws_sqs_queue.dlq.name]
          ]
          stat = "Maximum", period = 60
        }
      }
    ]
  })
}

