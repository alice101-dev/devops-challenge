# SNS topic that CloudWatch alarms publish to.
#
# Not encrypted on purpose: CloudWatch cannot publish to a topic encrypted with the
# AWS-managed key (alias/aws/sns), and alarms would then fail silently. Alarm
# payloads hold no customer data. Use a customer-managed KMS key with a key policy
# for cloudwatch.amazonaws.com if that changes.
resource "aws_sns_topic" "this" {
  #checkov:skip=CKV_AWS_26:CloudWatch alarms cannot publish to the AWS-managed SNS key; payloads hold no customer data.
  name = var.name

  tags = var.tags
}

resource "aws_sns_topic_subscription" "this" {
  for_each = { for s in var.subscriptions : "${s.protocol}:${s.endpoint}" => s }

  topic_arn = aws_sns_topic.this.arn
  protocol  = each.value.protocol
  endpoint  = each.value.endpoint
}
