# Foundation checks

Use the [supported Python version](../pyproject.toml) and a POSIX shell (Git Bash or WSL on Windows). The foundation scripts use the standard library. CI checks the minimum and latest stable Python on Windows and Linux, and runs pinned Ruff and actionlint.
Git is needed for revision diagnostics and their tests. The required `foundation`
check needs the skill change, lint and all four platform jobs to succeed.
Each platform treats default-encoding warnings as errors. See the
[merge requirements](repository-ruleset.md) for packaging, GitGuardian and
how to check a stacked PR against its own target.

```sh
sh scripts/check.sh
# For a committed PR, substitute its actual remote target.
python3 scripts/check_skill_updates.py origin/main HEAD
# Windows Git Bash, when Python is installed as python rather than python3:
PYTHON=python sh scripts/check.sh
# Strict encoding audit (use python instead of python3 on Windows):
python3 -X warn_default_encoding -W error::EncodingWarning -m unittest discover -s tests
python3 scripts/check_foundation.py --json
python3 scripts/check_foundation.py --ready --json
```

The shared entrypoint validates metadata, versions, skills, local Markdown links, the public documentation build and its HTML links, and unit tests. In PR CI it also requires a documentation impact decision in the PR body. README, catalog and CI use the same entrypoint. Foundation validator JSON includes `ok`, deterministic `errors`, and `ready` (whether discovery checks were requested). Failures exit nonzero.

The [schemas](../schemas/README.md) own field shapes. The Python gate adds internal-path/reference/dependency checks and ready/active semantics. Tests cover multi-error diagnostics, malformed structures, schema/constant parity, SemVer, service generation and rollback, link failures, CI command agreement and ruleset dry-run behavior.

For actual application suites follow the [test contract](../.agents/skills/app-launchpad/references/testing.md) and [evidence rules](../.agents/skills/app-launchpad/references/evidence.md). Record real commands/prerequisites in the relevant service skill after stack selection. `examples/` is synthetic reference material and never execution proof or a cataloged service. Raw local artifacts remain ignored under `qa/local/` or `qa/raw/`.

`PYTHON` selects one executable (a quoted path may contain spaces), not a command
plus arguments. On Windows, use `py -3` to locate/install Python if needed, then
set `PYTHON` to that executable; `PYTHON="py -3"` is not supported. UTF-8 mode is
not required. Symlink tests skip only when the platform denies or lacks symlink
creation; path, collision and lock tests still run. Missing review commits produce
a warning when Git history is available; fetch history or review and refresh the
continuation. Source archives can validate without Git history.

## Build 11 workflow checks

Run the full simulator suite described below. To isolate changes against web 2.17.0, append these selectors to the Xcode test command.

```sh
-only-testing:SalesDroneTests/Web217ParityTests \
-only-testing:SalesDroneUITests/WorkspaceParityUITests \
-only-testing:SalesDroneUITests/LeadPhoneDirectoryUITests
```

[Contract tests](../SalesDroneTests/Web217ParityTests.swift) cover legacy and current product values, versioned edits and rename payloads, score batching, import workbooks and cursors, mail formatting, accessible text size and bounded telemetry. [Workspace UI tests](../SalesDroneUITests/WorkspaceParityUITests.swift) use a local URL protocol with synthetic roles and records. They exercise permission-filtered navigation, team drilldown, device test requests, product editing, rename progress, email replies and import error review. A simulated response proves client behavior only.

After a clean build, run `python3 scripts/check-ios-interactions.py` against the generated SwiftUI report. For connected review, use an isolated QA workspace with both a restricted user and an administrator. Add a second product to a legacy lead, reload in the web workspace and filter by each product. Verify a rename on disposable active and archived leads, including progress and a stale-version refusal. Compare the same date range in Team. Verify imported comments and row errors against a fictional workbook. Confirm email delivery to a controlled mailbox, actual notification receipt on a push-capable device, and telemetry redaction independently. Never test resets or bulk writes against customer records.

## Build 10 cache and dashboard checks

Run both simulator suites using the [full run command](#iphone-compatibility) below. For a focused run, add the following test selectors to the same command.

```sh
-only-testing:SalesDroneTests/RecentReadsTests \
-only-testing:SalesDroneTests/RepRefreshTests \
-only-testing:SalesDroneUITests/WorkspaceParityUITests
```

[Cache tests](../SalesDroneTests/RecentReadsTests.swift) count requests against an isolated transport and advance a monotonic clock to check expiry. They cover separate clients, query variants, invalidation, cancellation, malformed responses, concurrent requests and memory limits. [Screen tests](../SalesDroneUITests/WorkspaceParityUITests.swift) attach Today and Workspace screenshots with fictional records. Inspect the six Today metrics, compare the two weekly totals for each series and open Insights from both tabs. Confirm a partial date range has a single total. Run `python3 scripts/check-ios-interactions.py` after building the scheme.

## Build 9 workspace checks

Use the SalesDrone scheme, the iPhone Air on iOS 27.2 and the iPhone 15 Pro on iOS 17.5. The workspace UI tests inject a simulator-only account and HTTP transport. Its dashboard reports 1,300 leads while its directory serves a single synthetic record. The Today assertion catches use of a directory page as a workspace total. The tests also open a company’s lead, read and reply to a pilot email, persist email preferences, and exercise a viewer's permissions. The isolated transport serves only its own fixture host. [Simulator scenarios](../SalesDroneUITests/WorkspaceParityUITests.swift) · [Unit tests](../SalesDroneTests/WorkspaceParityTests.swift)

Use a signed push-capable build and Firebase APNs credentials to test a real notification after simulator review. Confirm a physical tap opens the authorized record, then disable alerts or sign out and verify that delivery stops. [Companion server change](https://github.com/theharithsa/SalesDrone/pull/324)

## iPhone compatibility

### Public source check

On 12 December 2026, Xcode 27.2 built the [candidate source](https://github.com/theharithsa/SalesDrone-Mobile-iOS/commit/3198552776d604f53dff3030adb96e23d96e3087) without the private Firebase registration. All 30 unit, API and UI tests passed on **iPhone 15 Pro (iOS 17.5)** and again on **iPhone Air (iOS 27.2)** with zero skips. Both ran the same simulator build using fictional data. The device archive contained the arm64 executable, compiled icon, privacy manifest and Dynatrace framework and declared iOS 16.0 as its minimum version. This archive was unsigned.

The public landing-page preview also passed on Chromium and WebKit at widths of 320, 390, 1024 and 1440 pixels. The walkthrough checked light and dark screenshots, keyboard access, playback and captions, the web comparison link and the privacy guide. The test Mac keeps the Xcode result bundles and browser logs under `~/Library/Caches/SalesDrone/Release-1.0-QA/source-3198552/`.

### Release candidate matrix

On 12 December 2026, we tested SalesDrone 1.0 (1) on 19 device and OS combinations using Xcode 27.2 (27B52), the offline demo and isolated API fixtures. The full suite contains 24 unit and API tests plus six UI tests covering lead edits, archive and restore, preferences, callback and follow-up persistence, search, workspace navigation and the bottom tabs. The focused UI test taps Today, Leads, Tasks, Workspace and Search by accessible name and verifies each destination.

| Simulator | iOS tested with all 30 tests | iOS tested with the focused navigation test |
| --- | --- | --- |
| iPhone 15 Pro | 17.5 | 27.2 |
| iPhone 15 Pro Max | 27.2 | 17.5 |
| iPhone 16 | 18.6 | — |
| iPhone 16 Plus, 16 Pro, 16 Pro Max, 16e | — | 18.6 on each |
| iPhone Air | 27.2 | 26.0 and 27.2 |
| iPhone 17 | 26.0 | 27.2 |
| iPhone 17 Pro, 17 Pro Max, 17e | — | 27.2 on each |
| iPhone 18 Pro, 18 Pro Max | — | 27.2 on each |
| iPhone Duo | 27.2 (follow-up) | 27.2 (closed and open displays) |

The first pass recorded 163 passes, one failure and zero skips across 164 test executions. All five full suites passed. On iPhone Duo, the focused test looked for Today inside a tab bar. The accessibility hierarchy placed the five buttons in a toolbar. Once the test recognized that native presentation, the five-destination check passed on Duo in both closed and open positions, iPhone Air on iOS 27.2, and iPhone 15 on iOS 17.5. These four follow-up executions completed with zero skips.

Two additional full runs on the closed Duo each recorded 29 passes, one failure and zero skips. The callback persistence test attempted to tap Save while the keyboard was open, reported an invalid hit point and relaunched without saving the task. Submitting the field with Return and checking for form dismissal passed focused callback runs on Duo and Air with iOS 27.2 and iPhone 15 Pro with iOS 17.5. In the second full run, Save was still out of reach when XCTest checked it.

The final callback test waits for keyboard dismissal, scrolls the form when needed, and checks Save is hittable before tapping it. The generated task survived relaunch in three consecutive repetitions on the closed Duo. The same check also passed on Air with iOS 27.2 and iPhone 15 Pro with iOS 17.5. The final closed-Duo run passed all 30 tests with zero skips and no runtime warnings.

The iPhone 17 on iOS 26.0 also logged a UIKit view-hierarchy warning when opening the archived lead’s action menu. Its restore assertion passed.

The original per-device Xcode result bundles and runner summaries are in `~/Library/Caches/SalesDrone/Release-1.0-QA/runs-final/` on the test Mac. Corrected-test receipts are in `runs-final/follow-ups/` and `checks-final/` under the same cache. The run used `build-for-testing` once followed by `test-without-building` on each simulator. The full runs excluded the screenshot capture harness.

On a separate iPhone Air simulator running iOS 27.2, an XCUITest opened **Settings → Appearance → Liquid Glass**, moved the system slider to 0% and 100%, and returned to Today after each change. The bottom bar changed with the system preference. Rows 500 through 1599 of the two 1260 × 2736 screenshots matched pixel for pixel, confirming the central content stayed the same. The test passed. [System glass comparison](../design/ios/release-1.0/glass-appearance.png) · [Tab bars across iOS versions](../design/ios/release-1.0/tab-bars.png)

To repeat a full run, choose a simulator from `xcrun simctl list devices available`, set `UDID` to its identifier and set `RESULT` to a new path ending in `.xcresult`. Add `-only-testing:SalesDroneUITests/SalesDroneUITests/testIconOnlyTabsKeepAccessibleNamesAndNavigate` to the test command for a focused run.

```sh
xcodebuild test -project SalesDrone.xcodeproj -scheme SalesDrone \
  -destination "platform=iOS Simulator,id=$UDID" -parallel-testing-enabled NO \
  -resultBundlePath "$RESULT"
xcrun xcresulttool get test-results summary --path "$RESULT"
```

### Earlier compatibility checks

The iOS 16 deployment target compiled in the arm64 Release build. Simulator testing of the compatibility change on 11 December 2026 covered these combinations. The test runs used the offline demo and isolated API fixtures.

| Simulator | iOS | Result |
| --- | --- | --- |
| iPhone 15 | 17.5 and 27.2 | All 22 tests passed on each runtime |
| iPhone 16 | 18.6 and 27.2 | All 22 tests passed on each runtime |
| iPhone 15 Plus, 15 Pro, 15 Pro Max | 27.2 | Workspace and Inbox UI check passed on each model |
| iPhone 16 Plus, 16 Pro, 16 Pro Max, 16e | 27.2 | Workspace and Inbox UI check passed on each model |

All 95 test executions passed with zero skips. For per-device checks and commands, see the [evidence ledger](../qa/evidence.json). To repeat the checks, choose a compatible simulator in the [Xcode project](../SalesDrone.xcodeproj) and use **Product → Test**.

The iOS 16.4 baseline requires a compatible test device such as iPhone 14. Xcode 27.2 on the development Mac starts simulator support at iOS 17. A hosted macOS 15 runner with Xcode 26.3 also tried to install iOS 16.4, but its catalog did not supply the runtime and Apple’s historical disk image required sign-in. App execution on iOS 16 remains unverified. [Hosted baseline attempt](https://github.com/theharithsa/SalesDrone-Mobile-iOS/actions/runs/48842835899/job/150187150818)

## Dynatrace mobile verification

The instrumented app passed all 29 Xcode tests on iPhone 15 with iOS 17.5 and iPhone 16 with iOS 18.6. Each run included 24 unit and API tests and five UI tests. The unsigned Release device build retained the iOS 16.0 deployment target. The generated-source audit checked the named app handlers against the SwiftUI instrumentor report. [Interaction coverage](ios-interaction-coverage.md)

Separate Grail checks verified a mobile business event against a backend span, the names of nine consecutive actions, a reserved QA email tag and a repeated sequence after consent withdrawal. [Tenant receipts](observability.md#verified-in-the-tenant)
