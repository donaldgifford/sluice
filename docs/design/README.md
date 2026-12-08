# Design Documents

This directory contains detailed design documents for feature implementation.

## What are Design Documents?

Design documents describe **how a feature or system will be built**. Each design
document includes:

- **Overview**: What is being designed and why
- **Goals and Non-Goals**: Scope boundaries
- **Detailed Design**: Architecture, APIs, data models
- **Testing Strategy**: How the design will be validated
- **Migration Plan**: How to roll out the changes

## Creating a New Design Document

```bash
docz create design "Your Design Title"
```

## Design Status

- **Draft**: Initial draft, still being written
- **In Review**: Ready for review and feedback
- **Approved**: Approved and ready for implementation
- **Implemented**: Design has been fully implemented
- **Abandoned**: Design was not pursued

<!-- BEGIN DOCZ AUTO-GENERATED -->

## All Design

<!-- markdownlint-capture -->
<!-- markdownlint-disable MD013 -->

| ID          | Title                                           | Status      | Date       | Author         | Link                                                                                                           |
| ----------- | ----------------------------------------------- | ----------- | ---------- | -------------- | -------------------------------------------------------------------------------------------------------------- |
| DESIGN-0001 | sluice — Provider Mirror CLI                    | Implemented | 2026-07-27 | Donald Gifford | [0001-sluice-provider-mirror-cli.md](0001-sluice-provider-mirror-cli.md)                                       |
| DESIGN-0002 | Provider Mirror Bucket Terraform Module         | Draft       | 2026-07-27 | Donald Gifford | [0002-provider-mirror-bucket-terraform-module.md](0002-provider-mirror-bucket-terraform-module.md)             |
| DESIGN-0003 | Provider Mirror CI Pipelines                    | Draft       | 2026-07-27 | Donald Gifford | [0003-provider-mirror-ci-pipelines.md](0003-provider-mirror-ci-pipelines.md)                                   |
| DESIGN-0004 | Policy Library, Generator, and OCI Distribution | Draft       | 2026-07-27 | Donald Gifford | [0004-policy-library-generator-and-oci-distribution.md](0004-policy-library-generator-and-oci-distribution.md) |
| DESIGN-0005 | S3-Compatible Storage Backends                  | Draft       | 2026-09-15 | Donald Gifford | [0005-s3-compatible-storage-backends.md](0005-s3-compatible-storage-backends.md)                               |

<!-- markdownlint-restore -->
<!-- END DOCZ AUTO-GENERATED -->
