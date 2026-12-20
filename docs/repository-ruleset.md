# Baseline repository protection

SalesDrone uses [main protection](https://github.com/theharithsa/SalesDrone-Mobile-iOS/rules/29961538)
and a [separate rule for stacked PR bases](https://github.com/theharithsa/SalesDrone-Mobile-iOS/rules/29961562).
Each requires a PR, a current base, resolved review threads and all nine checks.
No actor has a bypass. Force pushes are blocked. Only main has deletion protection,
so merged short-lived branches can be removed. The sole maintainer can merge
without a second approver once the requirements pass.

## Before opening a PR

1. Update each affected service's `SKILL.md` and `continuation.md` in the same PR.
   The [catalog](../skills/catalog.json) maps source, tests and contracts to services.
   Include a matching pair for documentation, dependency and configuration work too.
   Record what changed, how to verify it and any remaining work.
2. Run `python3 scripts/check_skill_updates.py origin/main HEAD` with the actual
   target in place of `origin/main`, then run `sh scripts/check.sh`.
   The validator reads the target catalog and compares committed changes since
   the merge base. A catalog edit, a missing file, whitespace, HTML comments or a
   change already present on the target cannot satisfy the check alone.
   Reviewers still check the accuracy of the update.
3. Check the latest PR head in GitHub. Required checks come from the named GitHub
   Apps. The [ruleset script](../scripts/repository_ruleset.py) lists their exact
   job names and integration IDs.

| Publisher | Required results |
| --- | --- |
| GitHub Actions | `skill-updates`, `lint`, four `platform` jobs covering Linux and Windows on Python 3.11 and 3.x, `foundation` and `package` |
| GitGuardian | `GitGuardian Security Checks` |

The aggregate checks the skill, lint and matrix results even when a dependency
fails or is skipped. Packaging runs on every PR. Pages publication remains a
default-branch operation. The checks cover the repository workflows, without
claiming an Xcode build or device test.

## Older PRs and stacked work

An older green head can lack the new checks. Bring the protection workflow into
the branch, include the affected skills and rerun against the latest base.
If the head is itself a protected PR base, land corrections through a follow-up
PR into that branch, or use a fresh branch from the updated main. Do not push
directly to a protected base.

New topic branches remain writable. Before making one a PR target, include its
exact name in the stacked rule and verify the effective rules. Remove a name
only after its dependent PRs have moved or merged. Compare the current list with
`gh pr list --state open --limit 100 --json baseRefName`.

## Repository administration

Use the [authorization policy](../.agents/skills/app-launchpad/references/safety.md).
Preview locally first. The stacked preview takes the **full** list of non-main
targets, one flag per branch. The branch names below are examples.

```sh
repo=theharithsa/SalesDrone-Mobile-iOS
python3 scripts/repository_ruleset.py --repo "$repo"
python3 scripts/repository_ruleset.py --repo "$repo" --stack-base codex/topic --stack-base fix/example
gh api "repos/$repo/rulesets"
gh api "repos/$repo/rules/branches/main"
```

Add `--apply` only to the authorized preview. The script creates or updates
its named ruleset and verifies the saved settings. Check the effective rules
for each target too, URL-encoding slashes in branch names. Save the current
settings before changes. If a check stops reporting, restore the working job
and its name first. When changing the matrix or adding a PR job, verify its
publisher and result, update the required list and recheck GitHub. Recover a
misconfigured rule by restoring its last verified settings without a bypass.

[GitHub rules API](https://docs.github.com/en/rest/repos/rules)
