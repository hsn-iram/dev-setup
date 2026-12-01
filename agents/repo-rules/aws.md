---
description: AWS standards for infrastructure code and for working in AWS accounts
alwaysApply: true
---

# AWS

## Working in AWS accounts

- Change AWS only through infrastructure code. Run read-only AWS commands only; print anything that changes AWS for me to run.
- Never open or print secrets (Secrets Manager values, SSM SecureString parameters, keys), and never decrypt SOPS or KMS-encrypted files.

## IAM

- Least privilege: no `*` actions or resources unless the API requires it, and name which (`ecs:RegisterTaskDefinition` and `ecr:GetAuthorizationToken` have no resource-level permissions).
- Policies are `aws_iam_policy_document` data sources, never inline JSON.
- Service-role trust policies carry `aws:SourceArn` and `aws:SourceAccount` conditions.
- ECS: keep the execution role (what ECS uses to pull images, write logs and inject secrets) separate from the task role (what the code calls AWS with). A task that makes no AWS calls gets no task role.

## Data protection and exposure

- Encryption at rest and in transit by default, with KMS where the service supports it.
- Nothing public (S3 buckets, databases, admin ports such as 22 or 3389 from `0.0.0.0/0`) unless I ask.
- Database credentials in Secrets Manager use the RDS JSON shape (`username`, `password`, `host`, `port`, `dbname`), not connection strings.

## Tagging

- Tags come from the root `aws` provider's `default_tags`; don't repeat them per resource.

## State

- S3 backends set `encrypt = true` with a KMS key, matching the repo's existing backends.
