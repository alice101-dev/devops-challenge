include "root" {
  path = find_in_parent_folders()
}

terraform {
  source = "${get_repo_root()}/modules//guardduty-2slack"
}

dependency "alerts" {
  config_path = "../alerts-topic"

  mock_outputs = {
    topic_arn = "arn:aws:sns:ap-southeast-3:111111111111:platform-alerts-prod"
  }
  mock_outputs_allowed_terraform_commands = ["validate", "plan"]
}

inputs = {
  name              = "guardduty-2slack"
  slack_webhook_url = "https://hooks.slack.example.invalid/services/T0ACME/B0ACME/not-a-real-webhook"
  min_severity      = 4
  alarm_actions     = [dependency.alerts.outputs.topic_arn]
}
