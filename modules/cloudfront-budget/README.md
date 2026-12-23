# cloudfront-budget

Emails you when CloudFront spend for the AWS account passes a monthly limit. It
ignores every other service, and one budget covers all of your sites, so call it
**once per account**, not once per site.

```hcl
module "cloudfront_budget" {
  source = "git::https://github.com/EZPowerShell/eztofu-static-site.git//modules/cloudfront-budget?ref=v1.0.0"

  email = "you@example.com"
}
```

A budget only sends an email, and billing data can lag by up to a day. It is the
backstop for slow traffic; use the site module's
[traffic shutoff](../../README.md#traffic-shutoff) to stop a fast flood.

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `email` | Address emailed when CloudFront spend passes the limit. | `string` | n/a | yes |
| `limit_usd` | Monthly CloudFront spend, in US dollars, above which the email is sent. | `number` | `1` | no |
| `name` | Name of the budget. Must be unique in the account. | `string` | `"cloudfront-sites"` | no |
| `tags` | Tags applied to the budget. | `map(string)` | `{}` | no |

## Outputs

| Name | Description |
|------|-------------|
| `budget_arn` | ARN of the CloudFront budget. |

## IAM permissions

`budgets:ViewBudget`, `budgets:ModifyBudget`, `budgets:TagResource`,
`budgets:UntagResource` and `budgets:ListTagsForResource`.
