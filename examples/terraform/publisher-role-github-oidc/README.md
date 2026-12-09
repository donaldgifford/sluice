# Publisher role example (GitHub OIDC)

An optional IAM role for the CI job that runs `sluice apply`. The
[mirror-bucket example](../mirror-bucket) creates no IAM; use this if you want
the role created for you, or copy the trust policy into your own role.

It assumes the account already has the GitHub Actions OIDC provider
(`token.actions.githubusercontent.com`). If it does not, create one
`aws_iam_openid_connect_provider` with client ID `sts.amazonaws.com` first.

## What it creates

- An IAM role whose trust policy allows `sts:AssumeRoleWithWebIdentity` only for
  workflows in `github_repository` running on `github_ref` (`refs/heads/main` by
  default). Pull requests and other branches get no publish credentials.
- An inline policy: the mirror-bucket example's `publisher_policy_json`.

The rendered trust policy:

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "GitHubActionsOnRef",
      "Effect": "Allow",
      "Principal": {
        "Federated": "arn:aws:iam::111122223333:oidc-provider/token.actions.githubusercontent.com"
      },
      "Action": "sts:AssumeRoleWithWebIdentity",
      "Condition": {
        "StringEquals": {
          "token.actions.githubusercontent.com:aud": "sts.amazonaws.com",
          "token.actions.githubusercontent.com:sub": "repo:example-org/approved-providers:ref:refs/heads/main"
        }
      }
    }
  ]
}
```

## Usage

```hcl
module "provider_mirror" {
  source = "./modules/mirror-bucket"

  bucket_name              = "org-tf-mirror"
  vpc_endpoint_ids         = ["vpce-0123456789abcdef0"]
  publisher_principal_arns = ["arn:aws:iam::111122223333:role/sluice-publisher"]
}

module "sluice_publisher" {
  source = "./modules/publisher-role-github-oidc"

  oidc_provider_arn     = "arn:aws:iam::111122223333:oidc-provider/token.actions.githubusercontent.com"
  github_repository     = "example-org/approved-providers"
  publisher_policy_json = module.provider_mirror.publisher_policy_json
}
```

`publisher_principal_arns` takes the role ARN as a literal: the bucket policy
and the role would otherwise depend on each other.

In the workflow that runs `sluice apply`:

```yaml
permissions:
  id-token: write
  contents: read

steps:
  - uses: aws-actions/configure-aws-credentials@v4
    with:
      role-to-assume: arn:aws:iam::111122223333:role/sluice-publisher
      aws-region: us-east-1
```
