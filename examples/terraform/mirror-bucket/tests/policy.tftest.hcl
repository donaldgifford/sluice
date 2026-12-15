# Statement-by-statement assertions on the rendered bucket policy. The policy
# is decoded and compared field by field, never string-matched. The AWS
# provider is mocked, so no credentials or network are needed.

mock_provider "aws" {}

variables {
  bucket_name      = "org-tf-mirror"
  vpc_endpoint_ids = ["vpce-0123456789abcdef0"]
}

run "renders_exactly_the_default_statements" {
  command = plan

  assert {
    condition = [for s in jsondecode(output.bucket_policy_json).Statement : s.Sid] == [
      "AllowMirrorReadFromVPCE",
      "DenyAnonymousReservedRead",
      "DenyInsecureTransport",
      "DenyObjectVersionDeletion",
      "DenyObjectDeletion",
    ]
    error_message = "Default policy must render exactly the five default statements, in order."
  }

  assert {
    condition     = jsondecode(output.bucket_policy_json).Version == "2012-10-17"
    error_message = "Policy version must be 2012-10-17."
  }
}

run "allow_mirror_read_from_vpce" {
  command = plan

  assert {
    condition = jsondecode(output.bucket_policy_json).Statement[0] == {
      Sid       = "AllowMirrorReadFromVPCE"
      Effect    = "Allow"
      Principal = "*"
      Action    = "s3:GetObject"
      Resource  = "arn:aws:s3:::org-tf-mirror/*"
      Condition = {
        StringEquals = { "aws:sourceVpce" = ["vpce-0123456789abcdef0"] }
      }
    }
    error_message = "AllowMirrorReadFromVPCE must grant anonymous s3:GetObject on objects, only through the declared VPC endpoints."
  }
}

run "deny_anonymous_reserved_read" {
  command = plan

  assert {
    condition = jsondecode(output.bucket_policy_json).Statement[1] == {
      Sid       = "DenyAnonymousReservedRead"
      Effect    = "Deny"
      Principal = "*"
      Action    = "s3:GetObject"
      Resource  = "arn:aws:s3:::org-tf-mirror/_*"
      Condition = {
        Null = { "aws:PrincipalArn" = "true" }
      }
    }
    error_message = "DenyAnonymousReservedRead must deny unauthenticated reads of every _-prefixed key."
  }
}

run "deny_insecure_transport" {
  command = plan

  assert {
    condition = jsondecode(output.bucket_policy_json).Statement[2] == {
      Sid       = "DenyInsecureTransport"
      Effect    = "Deny"
      Principal = "*"
      Action    = "s3:*"
      Resource  = ["arn:aws:s3:::org-tf-mirror", "arn:aws:s3:::org-tf-mirror/*"]
      Condition = {
        Bool = { "aws:SecureTransport" = "false" }
      }
    }
    error_message = "DenyInsecureTransport must deny every action over plain HTTP on the bucket and its objects."
  }
}

run "deny_object_version_deletion" {
  command = plan

  assert {
    condition = jsondecode(output.bucket_policy_json).Statement[3] == {
      Sid       = "DenyObjectVersionDeletion"
      Effect    = "Deny"
      Principal = "*"
      Action    = "s3:DeleteObjectVersion"
      Resource  = "arn:aws:s3:::org-tf-mirror/*"
    }
    error_message = "DenyObjectVersionDeletion must be an unconditional deny when no break-glass principals are set."
  }
}

run "deny_object_deletion" {
  command = plan

  assert {
    condition = jsondecode(output.bucket_policy_json).Statement[4] == {
      Sid       = "DenyObjectDeletion"
      Effect    = "Deny"
      Principal = "*"
      Action    = "s3:DeleteObject"
      Resource  = "arn:aws:s3:::org-tf-mirror/*"
    }
    error_message = "DenyObjectDeletion must be an unconditional deny when no publisher principals are set."
  }
}

run "bucket_policy_attaches_the_rendered_document" {
  command = plan

  assert {
    condition     = aws_s3_bucket_policy.mirror.policy == output.bucket_policy_json
    error_message = "The bucket policy resource must carry the rendered policy."
  }
}
