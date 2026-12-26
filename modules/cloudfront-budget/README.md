# cloudfront-budget

Emails you when CloudFront spend for the AWS account passes a monthly limit. One
budget covers all of your sites, so add it **once per account**.

```hcl
module "cloudfront_budget" {
  source = "git::https://github.com/EZPowerShell/eztofu-static-site.git//modules/cloudfront-budget?ref=v0.1.0"

  email = "you@example.com"
}
```

It only sends an email, and billing data can be up to a day behind. To take a site
offline during a traffic flood, use the
[traffic shutoff](../../README.md#traffic-shutoff).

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
