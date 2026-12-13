# Delivery

- [Issue-to-merge and release procedure](../.agents/skills/app-launchpad/references/github-release.md)
- [Authorization and safety](../.agents/skills/app-launchpad/references/safety.md)
- [Evidence states](../.agents/skills/app-launchpad/references/evidence.md)
- [PR documentation and Pages workflow](../.agents/skills/app-launchpad/references/product-launch.md#documentation-on-every-pr)
- [Baseline repository ruleset](repository-ruleset.md)
- [Template versions and consumer upgrades](versioning.md)

## SalesDrone for iOS

Use the [public iOS Project](https://github.com/users/theharithsa/projects/6) to plan changes to this repository. [File an issue](https://github.com/theharithsa/SalesDrone-Mobile-iOS/issues/new/choose) with the expected outcome and a check another person can repeat. Use sample data for examples. Choose **Bug** for broken behavior, **Feature** for a new capability and **Task** for maintenance or research. Use **Epic** for a parent that spans several changes.

| View | What to check |
| --- | --- |
| [All work](https://github.com/users/theharithsa/projects/6/views/1) | Find an issue or PR, including completed work and dependency updates. |
| [Kanban](https://github.com/users/theharithsa/projects/6/views/2) | Follow the status of work from Backlog to Done. |
| [Milestones](https://github.com/users/theharithsa/projects/6/views/3) | Compare the issues and PRs included in each outcome. |
| [Sprint planning](https://github.com/users/theharithsa/projects/6/views/4) | Review open work by two-week sprint, including the unscheduled group. |
| [Roadmap](https://github.com/users/theharithsa/projects/6/views/5) | Review the sequence of milestones. Use Sprint for dates and keep unscheduled work visible. |

The repository owner reviews capacity at the start of each sprint. Move accepted work out of [Backlog triage](https://github.com/theharithsa/SalesDrone-Mobile-iOS/milestone/1) into an outcome such as the [build 9 pilot](https://github.com/theharithsa/SalesDrone-Mobile-iOS/milestone/4). Give the issue and its PR the same milestone and sprint. Leave unplanned dependency updates in [Dependency maintenance](https://github.com/theharithsa/SalesDrone-Mobile-iOS/milestone/2). Check unfinished work before assigning it to another sprint.

### Intake and review

1. Issue forms target this Project when the reporter has Project write access. Check the [intake settings and verification record](https://github.com/theharithsa/SalesDrone-Mobile-iOS/issues/25) for repository-wide auto-add. If an item is missing, add its URL to All work.
2. The issue workflow fills missing types. Milestone intake runs on issue events and when GitHub requests **Foundation checks** for a pull request. Only the default branch script reads GitHub metadata. A daily scan and manual dispatch repair open items without milestones. Keep existing milestone decisions when retrying.
3. Move scheduled work to **Planned**. Record prerequisites as issue dependencies, then move the issue to **Ready** once they clear. Set **In progress** during implementation and **In review** when the linked PR is ready.
4. Use `Refs #N` for a stacked PR or pending acceptance. Use `Closes #N` when the change targeting `main` meets the issue's acceptance checks. Verify the current revision's checks and obtain the owner's release decision before merging. Moving an issue to **Done** can close it. Confirm acceptance first.

Check the signed iPhone build separately from the source merge and the [pre-release site](https://theharithsa.github.io/SalesDrone-Mobile-iOS/). Record the build number, test result and distribution channel before closing a release milestone. See the [release walkthrough](promotion-walkthrough.md) for the verification record.

## Project-local Dynatrace skills

The repository includes `dt-obs-frontends` and `dt-setup-ios` from the official Dynatrace skill library at commit `7b281cfd442f43f9225cc8a58bdfacc561873d0a`. The iOS installer’s argument hint and compatibility declaration are nested under metadata for Codex validation. Both distributions and their upstream Apache 2.0 licenses are in [.agents/skills/dt-obs-frontends](../.agents/skills/dt-obs-frontends/) and [.agents/skills/dt-setup-ios](../.agents/skills/dt-setup-ios/). The existing App Launchpad and dt-obs distributions come from the template revision in [project.json](../project.json). [Dynatrace source revision](https://github.com/Dynatrace/dynatrace-for-ai/tree/7b281cfd442f43f9225cc8a58bdfacc561873d0a/skills)
