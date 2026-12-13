# SalesDrone iOS handoff

## Build 11 web workflow review

[Issue 29](https://github.com/theharithsa/SalesDrone-Mobile-iOS/issues/29) builds on [build 10](https://github.com/theharithsa/SalesDrone-Mobile-iOS/commit/3b58ed30b536bc7f013a399868bfa2162c14c9b0). On 13 December 2026, salesdrone.in reported [2.17.0](https://github.com/theharithsa/SalesDrone/tree/2c631009d21c4feee81f5a8c955b5d9b42804613). The [comparison](../../docs/web-and-iphone.md) covers the signed-in workspace. Check the deployed revision before repeating this review.

Build 11 adds multi-product leads, choice migrations, lead scores and layout, Book tools, quick navigation, display preferences, registered devices, formatted email, personal and team activity, research index status and spreadsheet review. The [test plan](../../docs/testing.md#build-11-workflow-checks) separates simulator fixtures from connected checks. The generated SwiftUI audit counted 184 button handlers, 94 selection bindings, 14 refresh handlers and 19 route links. No live tenant verification was performed for these changes.

The parent release passed 85 selected tests using local fixtures. A separate in-memory check of equivalent request bodies covered selecting a second product, exact filters before and after a choice rename, permission and version refusals, scores, display preferences, personal activity and import errors. The simulator suites use isolated accounts. Verify actual delivery, background jobs and device performance separately before release. Keep real accounts and signing settings outside source control.

## Build 10 dashboard and cache review

[Issue 27](https://github.com/theharithsa/SalesDrone-Mobile-iOS/issues/27) builds on the [build 9 branch](https://github.com/theharithsa/SalesDrone-Mobile-iOS/pull/24) at `f1b628f`. Review Today for metrics and upcoming work, Workspace for two weeks of activity and Insights for group drilldowns. The 30-second cache is per API client, holds up to 24 results with a 2 MiB encoded payload budget, and coalesces identical reads. It excludes account checks, record details and all mutations. Use the [cache and screen checks](../../docs/testing.md#build-10-cache-and-dashboard-checks) before the next device review.

[PR 28](https://github.com/theharithsa/SalesDrone-Mobile-iOS/pull/28) contains the implementation at [b4a0a1b](https://github.com/theharithsa/SalesDrone-Mobile-iOS/commit/b4a0a1b47e20452332e09ba1e4be5fdb8097e22f). The [foundation run](https://github.com/theharithsa/SalesDrone-Mobile-iOS/actions/runs/49064430684) passed on Linux and Windows. The generated-source audit verified 162 button handlers, 81 selection bindings, 12 refresh callbacks and 19 value links covered by the route binding. A cache hit should produce no network trace or API response event.

On 13 December 2026, Xcode 27.2 ran 56 unit and API tests and 19 UI tests per simulator against fictional records. The iPhone Air on iOS 27.2 passed all 75. The iPhone 15 Pro on iOS 17.5 passed 74 and skipped the iOS 26 tab minimization check. Neither run had failures. Screenshots confirmed separate layouts in light and dark appearances. Today also fit the largest Dynamic Type setting on the 15 Pro. The first read and two immediate revisits used one dashboard request. Two overlapping searches used one request.

Before a device pilot, repeat a filter, change a lead from a second client, refresh the directory and compare both tabs with the same account and day range. Check that the series selector produces a named action and a forced read creates a trace-linked response event. Physical deployment, production telemetry, merge and distribution are pending.

## Build 9 workspace review

The simulator candidate opens on the authorized server dashboard. Tasks, callbacks and recent enquiries follow the metrics. Company drilldowns, compound lead filters, batch preview, lead history, tasks, pilot email, spreadsheet review and the admin screens use SwiftUI and the existing v1 endpoints. Keep synthetic accounts confined to the Debug simulator transport. The same build can reach the production API only when separately configured and signed.

Run both test targets on an iPhone Air and an iPhone 15 Pro. Inspect the preserved dashboard screenshot, open a company and its lead, send a preference change with the fixture account, and check that a read-only account cannot reach administrative controls. The next physical check covers authenticated workflows and an APNs reminder with the proper signing profile and Firebase APNs key. [Feature guide](../../docs/web-and-iphone.md) · [Server review](https://github.com/theharithsa/SalesDrone/pull/324)


The owner approved design revision 3 and its motion walkthrough on 11 December 2026. The runnable app is [SalesDrone.xcodeproj](../../SalesDrone.xcodeproj). The project has a shared SalesDrone scheme, an iOS 16 deployment target, SwiftUI screens, a native unit-test target and a UI-test target. [Run and configure the app](../../README.md) · [Screen designs](../../design/ios/SalesDrone-iOS-design-review.pdf) · [Motion walkthrough](../../design/ios/SalesDrone-iOS-motion-review.mp4)

## Implemented

Build 8 uses a native launch storyboard and a matching SalesDrone splash while Firebase checks the account and the first Today request runs. On startup changes, test a restored member with slow data, a signed-out launch, and a retry after a failed membership lookup. [Session startup tests](../../SalesDroneTests/AppStartupTests.swift)

Build 7 keeps interrupted pull-to-refresh requests from showing a Retry banner on Today. Check cancellation with loaded workspace data, then test a network failure and a successful retry. [Workspace refresh tests](../../SalesDroneTests/RepRefreshTests.swift)

Build 5 loads sales stage results through the same scoped filter endpoint as the web directory. A page with a continuation cursor can have zero matches. Keep the active filter visible and test adding a lead while its stage is selected. [Directory filter tests](../../SalesDroneTests/LeadDirectoryFilterTests.swift)

Build 4 displays saved lead contact numbers and opens Phone from the lead list or detail screen. Check restricted and archived leads, field visibility, and multiple-number selection whenever these shortcuts change. Use fictional contacts to test the handoff. Account photo rendering can be checked with the synthetic image fixture in `AccountAvatarTests`.

Build 2 reads the signed-in Google account photo from the workspace identity, with a same-user Firebase fallback on restore. About links to [salesdrone.in](https://salesdrone.in) and checks its public `version.json` independently of the installed iOS build. The modern tab bar uses outline symbols, a native Search destination and the system Liquid Glass material.

The signed-out screen offers Google sign-in and an isolated persistent demo. Today, Leads, Tasks, Workspace and Search use native tab navigation. Lead detail, the call and reminder sheets, Book mode, attachments, journey, inbox, appearance and workspace modules are backed by Swift state and actions. The demo uses fictional records. The live client uses Firebase Authentication, Google Sign-In and App Check with the existing versioned API. The client checks active membership and capabilities, supports invitation acceptance and preserves idempotency keys for retryable writes. Spreadsheet import accepts Excel and CSV and supports sheet and column selection.

## Verification and next connected check

For the 1.0 release candidate, use the [device matrix](../../docs/testing.md) and [App Store preparation guide](../../docs/ios-release.md). Today, Leads, Tasks, Workspace and Search expose their spoken names on both the classic and glass tab bars. The classic branch supplies the accessibility label on the underlying system symbol. The modern branch keeps SwiftUI's native Search tab role and lets the OS render the glass. Build a fresh site preview from the repository root with `python3 scripts/build_public_docs.py --output dist/ios-preview`, using an empty output directory.

All 22 tests passed on the configured iPhone 17 simulator build, including the complete edit, archive and restore flow. Simulator checks use local demo data and URLSession fixtures. A separate check ran the Swift rep store against the existing backend’s Express router with isolated in-memory data and fixture identity and attestation. It exercised preferences, enquiry creation, a replayed call and follow-up, task changes, lead history and binary file transfer. The workspace check covered dashboard, inbox, team, archives, import preview, reports, assistant conversations, hygiene job creation and settings responses. Worker completion, cloud identity and production persistence require a connected environment.

A separate iPhone 17e run passed three checks against the installed `com.salesdrone.app` target with Dark Mode, Accessibility Large text and Reduce Transparency enabled. The callback and follow-up survived relaunch, and Search returned Anika Rao for “Northline”. At accessibility sizes, Today gives the callback time and telephone artwork separate space, and Lead and Tasks use menu pickers. The Today and Lead accessibility audit reported no missing element descriptions or hit-region findings. It flagged possible clipping of the native Search placeholder on Today. The active field displayed the full query in the small-screen capture. Full VoiceOver traversal and physical-device testing are pending. The [local evidence ledger](../../qa/evidence.json) records the test receipts and earlier harness failures.

Firebase iOS app `com.salesdrone.app` is registered in the existing `sales-drone-avinya` project. The Google sign-in provider is enabled. Both the Debug simulator build and unsigned Release device build contain the matching Firebase plist and registered OAuth callback. The deployed `/api/v1/me` returns the expected `401 UNAUTHENTICATED` response to a request without credentials. The configured simulator launched the Google account page from **Continue with Google**. The Pilot simulator successfully exchanged its temporary registration for an App Check proof. After the owner signed in, the live SalesDrone workspace opened with demo mode inactive. The temporary simulator debug registration was removed, and the console showed no registered debug tokens. Use a matched team and provisioning profile for a physical phone. Test an invitation, a revoked lead and a call that appears exactly once in the web app after retry. TestFlight distribution and physical-device checks remain pending.

## Dynatrace monitoring

The app links Dynatrace OneAgent through Swift Package Manager. From build 3, monitoring starts by default. An explicit choice in **Usage privacy** persists when the app is reopened or updated. The app applies the authenticated email tag at sign-in and on session restoration. API response events use the outbound attempt’s W3C trace ID.

A read-only workspace access check on iPhone 16 produced a mobile HTTP 401 business event that joined to the API server span in Grail. The preceding attempt also produced a native HTTP event linked to its server trace. For the observed iPhone 15 control labels and the limits of that check, see the [tenant receipts](../../docs/observability.md#verified-in-the-tenant). Successful authenticated writes and the production email tag still need an opted-in member session for verification. [Local monitoring skills](../README.md)
