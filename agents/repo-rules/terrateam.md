---
description: Working with Terrateam (now Stategraph Orchestration) plans and applies in pull requests
alwaysApply: true
---

# Terrateam and Stategraph

Terrateam's pull-request orchestration is now Stategraph Orchestration. Repos set up earlier still use `terrateam` comment commands and a `.terrateam/` config; follow whichever the repo uses.

## Plans and applies

- I comment every plan and apply. Draft the comment, with the expected counts (`N to add, N to change, N to destroy`) and what to check in the plan output.
- Every push re-plans: one commit per PR plus one per review round, and don't merge the default branch in repeatedly.
- Re-plan before applying if anything outside the PR changed what the plan reads, such as another apply or a CI deploy.
- Check which OpenTofu or Terraform version ran in the plan output: a directory's version file can override the config's `engine`.

## Config

- New non-`.tf` inputs a plan reads (templates, scripts, encrypted files) need the directory's `when_modified` patterns, or changing them won't trigger a plan.

## Locks

- An apply locks the directories it changes, so no other pull request applies over them, and another open PR on the same directory can block yours. Before editing a file other PRs may touch: `gh pr list --search <file>`.
- Terrateam already locks per directory; don't add backend state locking (`use_lockfile`, DynamoDB) without asking.
