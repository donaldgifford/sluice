# Variable validation: each run feeds one bad input and expects exactly that
# variable's validation to fail the plan.

mock_provider "aws" {}

variables {
  bucket_name      = "org-tf-mirror"
  vpc_endpoint_ids = ["vpce-0123456789abcdef0"]
}

run "rejects_empty_vpc_endpoint_ids" {
  command = plan

  variables {
    vpc_endpoint_ids = []
  }

  expect_failures = [var.vpc_endpoint_ids]
}

run "rejects_malformed_vpc_endpoint_id" {
  command = plan

  variables {
    vpc_endpoint_ids = ["vpc-0123456789abcdef0"]
  }

  expect_failures = [var.vpc_endpoint_ids]
}

run "rejects_invalid_bucket_name" {
  command = plan

  variables {
    bucket_name = "Org_TF_Mirror"
  }

  expect_failures = [var.bucket_name]
}

run "rejects_malformed_publisher_arn" {
  command = plan

  variables {
    publisher_principal_arns = ["sluice-publisher"]
  }

  expect_failures = [var.publisher_principal_arns]
}

run "rejects_malformed_break_glass_arn" {
  command = plan

  variables {
    break_glass_principal_arns = ["arn:aws:s3:::not-a-principal"]
  }

  expect_failures = [var.break_glass_principal_arns]
}

run "rejects_malformed_policy_admin_arn" {
  command = plan

  variables {
    policy_admin_principal_arns = ["111122223333"]
  }

  expect_failures = [var.policy_admin_principal_arns]
}
