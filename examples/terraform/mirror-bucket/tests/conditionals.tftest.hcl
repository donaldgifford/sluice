# The conditional renders: exception lists empty vs populated, and the policy
# mutation guard on vs off. Statements are looked up by Sid from the decoded
# policy, never string-matched.

mock_provider "aws" {}

variables {
  bucket_name      = "org-tf-mirror"
  vpc_endpoint_ids = ["vpce-0123456789abcdef0"]
}

run "break_glass_populated_adds_exception" {
  command = plan

  variables {
    break_glass_principal_arns = ["arn:aws:iam::111122223333:role/break-glass"]
  }

  assert {
    condition = one([for s in jsondecode(output.bucket_policy_json).Statement : s if s.Sid == "DenyObjectVersionDeletion"]) == {
      Sid       = "DenyObjectVersionDeletion"
      Effect    = "Deny"
      Principal = "*"
      Action    = "s3:DeleteObjectVersion"
      Resource  = "arn:aws:s3:::org-tf-mirror/*"
      Condition = {
        ArnNotLike = { "aws:PrincipalArn" = ["arn:aws:iam::111122223333:role/break-glass"] }
      }
    }
    error_message = "A populated break-glass list must exempt exactly those principals from DenyObjectVersionDeletion."
  }
}

run "break_glass_empty_is_unconditional" {
  command = plan

  assert {
    condition     = !contains(keys(one([for s in jsondecode(output.bucket_policy_json).Statement : s if s.Sid == "DenyObjectVersionDeletion"])), "Condition")
    error_message = "An empty break-glass list must render DenyObjectVersionDeletion with no Condition."
  }
}

run "publisher_populated_adds_exception" {
  command = plan

  variables {
    publisher_principal_arns = ["arn:aws:iam::111122223333:role/sluice-publisher"]
  }

  assert {
    condition = one([for s in jsondecode(output.bucket_policy_json).Statement : s if s.Sid == "DenyObjectDeletion"]) == {
      Sid       = "DenyObjectDeletion"
      Effect    = "Deny"
      Principal = "*"
      Action    = "s3:DeleteObject"
      Resource  = "arn:aws:s3:::org-tf-mirror/*"
      Condition = {
        ArnNotLike = { "aws:PrincipalArn" = ["arn:aws:iam::111122223333:role/sluice-publisher"] }
      }
    }
    error_message = "A populated publisher list must exempt exactly those principals from DenyObjectDeletion."
  }

  assert {
    condition     = !contains(keys(one([for s in jsondecode(output.bucket_policy_json).Statement : s if s.Sid == "DenyObjectVersionDeletion"])), "Condition")
    error_message = "Publishers must not be exempted from DenyObjectVersionDeletion."
  }
}

run "policy_mutation_guard_on" {
  command = plan

  variables {
    policy_admin_principal_arns = ["arn:aws:iam::111122223333:role/terraform"]
  }

  assert {
    condition = one([for s in jsondecode(output.bucket_policy_json).Statement : s if s.Sid == "DenyPolicyMutation"]) == {
      Sid       = "DenyPolicyMutation"
      Effect    = "Deny"
      Principal = "*"
      Action    = ["s3:PutBucketPolicy", "s3:DeleteBucketPolicy"]
      Resource  = "arn:aws:s3:::org-tf-mirror"
      Condition = {
        ArnNotLike = { "aws:PrincipalArn" = ["arn:aws:iam::111122223333:role/terraform"] }
      }
    }
    error_message = "With admins set and the guard enabled, DenyPolicyMutation must exempt exactly the admins."
  }

  assert {
    condition     = length(jsondecode(output.bucket_policy_json).Statement) == 6
    error_message = "The guard must add one statement to the five defaults."
  }
}

run "policy_mutation_guard_disabled" {
  command = plan

  variables {
    policy_admin_principal_arns  = ["arn:aws:iam::111122223333:role/terraform"]
    enable_policy_mutation_guard = false
  }

  assert {
    condition     = !contains([for s in jsondecode(output.bucket_policy_json).Statement : s.Sid], "DenyPolicyMutation")
    error_message = "A disabled guard must not render DenyPolicyMutation."
  }
}

run "policy_mutation_guard_without_admins" {
  command = plan

  assert {
    condition     = !contains([for s in jsondecode(output.bucket_policy_json).Statement : s.Sid], "DenyPolicyMutation")
    error_message = "An empty admin list must not render DenyPolicyMutation, which would lock out Terraform."
  }
}
