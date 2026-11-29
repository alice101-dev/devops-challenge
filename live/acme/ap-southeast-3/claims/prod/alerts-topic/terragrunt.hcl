include "root" {
  path = find_in_parent_folders()
}

terraform {
  source = "${get_repo_root()}/modules//alerts-topic"
}

# Email subscriptions stay "PendingConfirmation" until someone clicks the link in the
# AWS email. Check after apply: aws sns list-subscriptions-by-topic --topic-arn <arn>
inputs = {
  name = "claims-alerts-prod"
  subscriptions = [
    { protocol = "email", endpoint = "claims-oncall@acme-insure.example" },
    { protocol = "email", endpoint = "platform@acme-insure.example" },
  ]
}
