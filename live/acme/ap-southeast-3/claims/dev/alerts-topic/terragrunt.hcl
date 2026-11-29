include "root" {
  path = find_in_parent_folders()
}

terraform {
  source = "${get_repo_root()}/modules//alerts-topic"
}

inputs = {
  name = "claims-alerts-dev"
  subscriptions = [
    { protocol = "email", endpoint = "platform@acme-insure.example" },
  ]
}
