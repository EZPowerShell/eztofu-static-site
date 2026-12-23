variable "email" {
  description = "Address emailed when CloudFront spend passes the limit."
  type        = string

  validation {
    condition     = can(regex("^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$", var.email))
    error_message = "email must be an email address."
  }
}

variable "limit_usd" {
  description = "Monthly CloudFront spend, in US dollars, above which the email is sent. The default suits small sites, which normally cost $0 within CloudFront's always-free tier."
  type        = number
  default     = 1

  validation {
    condition     = var.limit_usd > 0
    error_message = "limit_usd must be greater than zero."
  }
}

variable "name" {
  description = "Name of the budget. Must be unique in the account."
  type        = string
  default     = "cloudfront-sites"
}

variable "tags" {
  description = "Map of tags to apply to the budget."
  type        = map(string)
  default     = {}
}
