output "budget_arn" {
  description = "ARN of the CloudFront budget."
  value       = aws_budgets_budget.this.arn
}
