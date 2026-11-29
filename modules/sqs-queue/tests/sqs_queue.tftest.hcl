# Plan-only: the queues have prevent_destroy, so an apply-based test could not clean up.
mock_provider "aws" {
  override_during = plan

  mock_resource "aws_sqs_queue" {
    defaults = {
      arn = "arn:aws:sqs:ap-southeast-3:111111111111:test-queue-dlq"
    }
  }
}

variables {
  name          = "test-queue"
  alarm_actions = ["arn:aws:sns:ap-southeast-3:111111111111:test-alerts"]
}

run "creates_queue_and_dlq" {
  command = plan

  assert {
    condition     = aws_sqs_queue.this.name == "test-queue"
    error_message = "Queue should use the given name"
  }

  assert {
    condition     = aws_sqs_queue.dlq.name == "test-queue-dlq"
    error_message = "Dead-letter queue should be named <name>-dlq"
  }
}

run "redrive_uses_max_receive_count" {
  command = plan

  variables {
    max_receive_count = 3
  }

  assert {
    condition     = jsondecode(aws_sqs_queue.this.redrive_policy).maxReceiveCount == 3
    error_message = "Redrive policy should use max_receive_count"
  }
}

run "alarms_notify_someone" {
  command = plan

  assert {
    condition     = aws_cloudwatch_metric_alarm.oldest_message_age.alarm_actions == toset(var.alarm_actions)
    error_message = "Oldest-message-age alarm should notify alarm_actions"
  }

  assert {
    condition     = aws_cloudwatch_metric_alarm.dlq_messages.alarm_actions == toset(var.alarm_actions)
    error_message = "DLQ alarm should notify alarm_actions"
  }

  assert {
    condition     = aws_cloudwatch_metric_alarm.dlq_messages.dimensions.QueueName == "test-queue-dlq"
    error_message = "DLQ alarm should watch the dead-letter queue"
  }
}

run "rejects_alarm_without_actions" {
  command = plan

  variables {
    alarm_actions = []
  }

  expect_failures = [var.alarm_actions]
}
