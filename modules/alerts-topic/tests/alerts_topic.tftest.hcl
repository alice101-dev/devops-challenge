mock_provider "aws" {
  mock_resource "aws_sns_topic" {
    defaults = {
      arn = "arn:aws:sns:ap-southeast-3:111111111111:test-alerts"
    }
  }
}

variables {
  name = "test-alerts"
  subscriptions = [
    { protocol = "email", endpoint = "oncall@example.com" },
  ]
}

run "creates_topic_and_subscription" {
  command = apply

  assert {
    condition     = aws_sns_topic.this.name == "test-alerts"
    error_message = "Topic should use the given name"
  }

  assert {
    condition     = length(aws_sns_topic_subscription.this) == 1
    error_message = "Each subscription should become an SNS subscription"
  }
}

run "rejects_topic_without_subscribers" {
  command = plan

  variables {
    subscriptions = []
  }

  expect_failures = [var.subscriptions]
}
