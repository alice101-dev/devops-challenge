variable "name" {
  description = "SNS topic name."
  type        = string
}

variable "subscriptions" {
  description = "Who gets notified. Email subscriptions must be confirmed from the inbox before they receive anything."
  type = list(object({
    protocol = string
    endpoint = string
  }))

  validation {
    condition     = length(var.subscriptions) > 0
    error_message = "An alerts topic without subscribers notifies nobody. Add at least one subscription."
  }

  validation {
    condition     = alltrue([for s in var.subscriptions : contains(["email", "https", "lambda"], s.protocol)])
    error_message = "Supported protocols: email, https (e.g. PagerDuty), lambda."
  }
}

variable "tags" {
  description = "Extra tags."
  type        = map(string)
  default     = {}
}
