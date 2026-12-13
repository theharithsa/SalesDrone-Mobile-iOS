# Foundation tooling continuation

The repository owner maintains [SalesDrone for iOS](https://github.com/users/theharithsa/projects/6). See [issue #25](https://github.com/theharithsa/SalesDrone-Mobile-iOS/issues/25) for the setup record and [delivery](../../docs/delivery.md) for the saved views.

- On 13 December 2026, the review of [main](https://github.com/theharithsa/SalesDrone-Mobile-iOS/commit/c0310c11d017eb2284fa365ed709ece21db1aa03) found the [PR milestone trigger blocked before startup](https://github.com/theharithsa/SalesDrone-Mobile-iOS/actions/runs/48979747843). The initial import covered issues and PRs #1 through #25. GitHub confirmed all 25 memberships, the paired milestones and the active sprint assignments.
- Run `sh scripts/check.sh` on the candidate. After the intake change reaches the default branch, verify the next PR's [milestone run](https://github.com/theharithsa/SalesDrone-Mobile-iOS/actions/workflows/project-milestones.yml), then read its assignment on GitHub. Use manual dispatch to repair open unassigned items. Confirm auto-add and the default repository separately in Project settings.
- Change tooling through an issue-linked PR. If service registration stops midway, inspect the working tree and active processes before recovering a stale catalog lock.
