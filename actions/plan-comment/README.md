# sluice plan-comment action

Runs `sluice validate`, then `sluice plan --json --detailed-exitcode`, renders
the plan with `sluice render-plan`, writes it to the job summary, and keeps one
sticky comment on the pull request. Each push updates that comment in place, so
the PR shows the current plan, not a history.

`sluice` must already be on `PATH`: run [`actions/setup`](../setup) first.

## Usage

```yaml
on:
  pull_request:
    paths: ["approved-providers/**"]

permissions:
  contents: read
  pull-requests: write # the sticky comment
  id-token: write # only if the read role is assumed through OIDC

jobs:
  plan:
    runs-on: ubuntu-latest # a runner that can reach the bucket
    steps:
      - uses: actions/checkout@v6
      - uses: aws-actions/configure-aws-credentials@v4
        with:
          role-to-assume: arn:aws:iam::111122223333:role/sluice-planner
          aws-region: us-east-1
      - uses: donaldgifford/sluice/actions/setup@v0.3.0
        with:
          version: 0.3.0
      - uses: donaldgifford/sluice/actions/plan-comment@v0.3.0
        id: plan
        with:
          config-dir: approved-providers
```

The planner role needs only `s3:ListBucket` and `s3:GetObject` on the mirror
bucket: the mirror-bucket example's `planner_policy_json` output. Plans never
write.

## Exit codes and outputs

The step fails only when `validate` or `plan` fails (`plan` exit 1). Exit 2,
changes present, is the normal path for an approval PR and passes.

| Output          | Meaning                                       |
| --------------- | --------------------------------------------- |
| `exitcode`      | `plan`'s exit: 0 no changes, 2 changes, 1 err |
| `has-changes`   | `"true"` when the plan has changes            |
| `plan-json`     | Path of the `plan --json` output              |
| `plan-markdown` | Path of the rendered Markdown                 |

## Standalone mode

`comment: "false"` writes the plan to the job summary only. Module and
infrastructure repos can use it as a check that their manifest still plans
cleanly, without a comment on every PR.

## Fork pull requests

A `pull_request` run from a fork gets a read-only `GITHUB_TOKEN` and no secrets,
whatever the workflow's `permissions` block says. The action then cannot post
its comment: it warns, keeps the plan in the job summary, and leaves the check
result to the plan itself. A fork PR also cannot assume an OIDC role, so reading
a private bucket fails there; run the plan on PRs from branches in the
governance repo.

Do not switch to `pull_request_target` to get a write token for forks. That
event runs with the base repository's secrets and permissions, and checking out
the fork's head there hands untrusted input to a job that holds them.

## Several mirrors on one PR

Give each plan its own `comment-id` (and `title`); each keeps its own sticky
comment.
