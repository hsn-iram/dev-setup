---
description: Standards for writing Terraform and OpenTofu code
alwaysApply: true
---

# Terraform and OpenTofu

Follow these when writing, refactoring or reviewing `.tf` and `.tftest.hcl` files. Apply them to new and edited code; leave existing code that differs unless the task is to change it. Where a repo's own rules are more specific, they win.

## Tooling

- Use the CLI the repo uses. If it runs OpenTofu (a `.opentofu-version` file or a `language` block), run `tofu`, never `terraform`: each can write state and lock files the other doesn't expect.
- A directory's `.opentofu-version` (or `.terraform-version`) decides which version runs.

## File structure

- No monolithic `main.tf` of resources. Split each root and module into:
  - `versions.tf`: `required_providers`, the backend (roots only) and the version constraint.
  - `providers.tf`: provider configuration, roots only. Child modules never configure providers; they declare `configuration_aliases`, and the caller passes `providers = { ... }`.
  - `variables.tf`, `locals.tf` (naming, tags, computed values), `outputs.tf` (only once something reads an output).
  - `<concern>.tf` by domain: `networking.tf`, `iam.tf`, `database.tf`, `logs.tf`.
- A root whose `main.tf` mostly calls modules is fine.

## Naming and formatting

- Canonical HCL (`fmt`), 2-space indent.
- `snake_case` for resource and data labels, variables, locals and outputs.
- Don't repeat the type in the label: `aws_s3_bucket.logs`, not `aws_s3_bucket.s3_bucket_logs`.
- `this` for a module's single primary instance of a type.
- Booleans start with `is_`, `enable_` or `create_` (`enable_deletion_protection`).
- Build names from one prefix local (for example `local.name`), never a repeated literal project name.
- Comments only for a constraint or a unit (`# GiB`, `# days`).

## Variables and outputs

- Every variable has a strict `type` (no `any` unless genuinely dynamic) and a `description`.
- `validation` blocks for formats, CIDRs, environments and allowed values.
- `sensitive = true` on anything holding a secret. No secret defaults or hard-coded credentials; secrets come from encrypted files in the root repo (for example SOPS).
- Settings come from the caller: per-environment values are module variables set by the root, not `var.env` maps or conditionals inside the module. Required fields have no default, so prod can't inherit a dev value.
- Every output has a `description`. No outputs unless something reads them.

## Resource logic and state safety

- `for_each` over maps or sets for multiple instances; `count` only for conditional creation (`count = var.x == null ? 1 : 0`).
- Rely on references for ordering. `depends_on` only for dependencies Terraform can't see (for example a policy attachment a service needs before it starts).
- No `local-exec`, `remote-exec`, `null_resource` or `terraform_data` workarounds unless I ask and you justify it.
- Names and keys are final before the first apply: renames destroy and recreate. No `moved` blocks in modules that also build prod.
- **Versions:**
  - OpenTofu: a `language { compatible_with { opentofu = "..." } }` block plus the directory's `.opentofu-version`. Terraform: `required_version`.
  - Providers: roots pin `~> X.Y`; modules declare a range (`>= 6.0, < 7.0`).
  - Don't change existing version files, provider pins or shared modules unless that's the task.
- **Lock files:** roots commit `.terraform.lock.hcl`. It changes only when provider requirements or versions change, with an expected diff. Reusable modules don't commit one. Never commit a lock file created by a local `init`.
- **State:** don't change existing backends; new roots copy the repo's existing backend.

## Module sources

- Callers pin a module by tag (`?ref=<tag>`). Tags can move unless the repo protects them; only a full 40-character commit SHA can't.
- If the same PR changes the called module, point at the branch or a relative path while in review, then pin a tag before merge.
- Leave existing calls alone unless asked. Tag bumps are their own small PR with a plan.

## Verification before a task is done

1. `fmt` on the directories you changed, then `fmt -check`. Never `fmt -recursive` from a repo root: it reformats unrelated files.
2. `init -backend=false && validate` in a `/tmp` copy, so no `.terraform/` or lock file lands in the repo. To validate a root against a local module change, point the copied module `source` at the local path.
3. `tflint`, then `trivy config .` or `checkov -d .`, on the changed directories; fix high and critical findings. If one isn't installed, say it wasn't run; installing needs my OK.
4. New modules get tests in `tests/*.tftest.hcl` with `mock_provider`, run with `test`.
5. When inputs or outputs change, update the module's README. Use `terraform-docs` only if the repo already does.
