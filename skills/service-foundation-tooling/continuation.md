# Foundation tooling continuation

## GitHub Project

GitHub's 19 December 2026 read-back showed 30 items on the public SalesDrone for iOS project and confirmed the repository link, all five views, and enabled intake, reopen, close, and merge workflows. [Project](https://github.com/users/theharithsa/projects/6) · [Workflows](https://github.com/users/theharithsa/projects/6/workflows)

On 15 December, the issue composer preselected SalesDrone-Mobile-iOS. Auto-add was saved for open issues and PRs from that repository. Reopening sets Backlog, and closing or merging sets Done. The Roadmap uses Sprint start and end, with undated items visible. [Settings verification](https://github.com/theharithsa/SalesDrone-Mobile-iOS/issues/25) · [Roadmap](https://github.com/users/theharithsa/projects/6/views/5)

## Repository intake and verification

GitHub blocked the pull request milestone trigger on the default branch before startup. The open intake PR changes the trigger to the Foundation workflow request and runs the default-branch script against GitHub metadata. It also connects the issue forms to the Project for reporters with Project write access. [Blocked workflow run](https://github.com/theharithsa/SalesDrone-Mobile-iOS/actions/runs/48979747843) · [PR #26](https://github.com/theharithsa/SalesDrone-Mobile-iOS/pull/26)

Run `sh scripts/check.sh` for the current candidate. Confirm the next new issue and PR each auto-add once and a reopened item returns to Backlog. After PR #26 merges, verify the next PR's milestone assignment and confirm a retry preserves its existing value. Use manual dispatch to repair open items missing milestones. [Follow-up checks](https://github.com/theharithsa/SalesDrone-Mobile-iOS/issues/25) · [Milestone workflow](https://github.com/theharithsa/SalesDrone-Mobile-iOS/actions/workflows/project-milestones.yml)

If service registration stops midway, inspect the working tree and active processes before recovering a stale catalog lock. [Recovery steps](SKILL.md#registration-and-recovery)
