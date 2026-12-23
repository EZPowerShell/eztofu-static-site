# Basic example

A minimal static site deployed with `eztofu-static-site`, plus a GitHub Actions
workflow that publishes the site on every push to `main`.

```
examples/basic/
├── main.tf                          module call; the only value to change is domain_name
├── providers.tf                     default provider + the us_east_1 alias the module needs
├── outputs.tf                       values the deploy workflow needs
├── site/                            the website (index.html, 404.html)
└── .github/workflows/deploy-site.yml  syncs site/ to S3 and invalidates CloudFront
```

The workflow only runs when this folder is the root of its own repository, so
copy the folder to a new repo to use it.

## 1. Create the infrastructure

Complete the [module prerequisites](../../README.md#prerequisites) first; at a
minimum, the Route 53 hosted zone for your domain must exist and be delegated.

1. In `main.tf`, set `domain_name` to your domain and `region` to the region the
   bucket should live in.
2. Add a backend block to `providers.tf` if you want remote state; this example
   uses local state.
3. Run:

   ```
   tofu init
   tofu apply
   ```

   The apply waits while ACM validates the certificate, usually a few minutes.

4. Note the outputs:

   ```
   bucket_name                = "example.com"
   cloudfront_distribution_id = "E1ABCDEF234567"
   site_url                   = "https://example.com"
   ```

## 2. Let GitHub Actions publish the site

The workflow signs in to AWS with OpenID Connect, so no access keys are stored in
GitHub.

1. **Add GitHub as an identity provider in IAM** (once per AWS account): provider
   URL `https://token.actions.githubusercontent.com`, audience `sts.amazonaws.com`.

2. **Create a deploy role** with this trust policy. Replace `OWNER/REPO` with the
   repository that holds the site, and `OWNER_ID` and `REPO_ID` with its numeric IDs:

   ```json
   {
     "Version": "2012-10-17",
     "Statement": [{
       "Effect": "Allow",
       "Principal": { "Federated": "arn:aws:iam::<ACCOUNT_ID>:oidc-provider/token.actions.githubusercontent.com" },
       "Action": "sts:AssumeRoleWithWebIdentity",
       "Condition": {
         "StringEquals": {
           "token.actions.githubusercontent.com:aud": "sts.amazonaws.com",
           "token.actions.githubusercontent.com:sub": "repo:OWNER@OWNER_ID/REPO@REPO_ID:ref:refs/heads/main"
         }
       }
     }]
   }
   ```

   Print the exact subject for your repository with:

   ```
   gh api repos/OWNER/REPO --jq '"repo:\(.owner.login)@\(.owner.id)/\(.name)@\(.id):ref:refs/heads/main"'
   ```

   Older repositories may still use the form without IDs,
   `repo:OWNER/REPO:ref:refs/heads/main`. If the workflow fails with
   *Not authorized to perform sts:AssumeRoleWithWebIdentity*, find the
   `AssumeRoleWithWebIdentity` event in CloudTrail and copy the subject from
   `userIdentity.userName`. Keep `StringEquals` and avoid wildcards: `repo:OWNER*`
   would also match other people's accounts that start with the same name.

3. **Give the role permission to publish**:

   ```json
   {
     "Version": "2012-10-17",
     "Statement": [
       {
         "Effect": "Allow",
         "Action": ["s3:ListBucket"],
         "Resource": "arn:aws:s3:::<bucket_name>"
       },
       {
         "Effect": "Allow",
         "Action": ["s3:PutObject", "s3:DeleteObject"],
         "Resource": "arn:aws:s3:::<bucket_name>/*"
       },
       {
         "Effect": "Allow",
         "Action": ["cloudfront:CreateInvalidation"],
         "Resource": "arn:aws:cloudfront::<ACCOUNT_ID>:distribution/<cloudfront_distribution_id>"
       }
     ]
   }
   ```

4. **Add repository variables** under Settings > Secrets and variables > Actions >
   Variables. None of these are secret:

   | Variable | Value |
   |---|---|
   | `AWS_REGION` | Region from `main.tf`, e.g. `us-east-2` |
   | `AWS_ROLE_ARN` | ARN of the deploy role |
   | `CLOUDFRONT_DISTRIBUTION_ID` | `cloudfront_distribution_id` output |
   | `SITE_BUCKET` | `bucket_name` output |

5. Push a change under `site/` to `main`, or run the workflow from the Actions tab.
   The site is live at `site_url` once the run finishes.
