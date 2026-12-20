# Foundation tooling continuation

## Branch protection

[Issue #31](https://github.com/theharithsa/SalesDrone-Mobile-iOS/issues/31) tracks enforcement.
The reviewed base was `c0310c11d017eb2284fa365ed709ece21db1aa03`.
On 19 December 2026 the GitHub rules API showed active [main](https://github.com/theharithsa/SalesDrone-Mobile-iOS/rules/29961538)
and [stacked branch](https://github.com/theharithsa/SalesDrone-Mobile-iOS/rules/29961562)
rules with nine required checks, strict base updates, resolved conversations and no bypass.
GitHub reported all nine current PR targets protected. The 12 pre-existing PRs
were blocked or behind their bases after activation.

The validator ran locally against those PR commit pairs. PRs #1 and #2 had no
service updates. PRs #14, #16, #18, #20 and #22 updated only the iOS continuation.
PR #24 also changed a script without the tooling pair. PRs #12, #26, #28 and #30 met
the file requirement. This comparison is separate from GitHub's current-head checks.

Use the [protection procedure](../../docs/repository-ruleset.md) to check new
targets and recover missing checks. Verify the first merged candidate and
current PR heads on GitHub. Changes to PR gates do not exercise the native app.
For interrupted service registration see [recovery](SKILL.md#registration-and-recovery).
