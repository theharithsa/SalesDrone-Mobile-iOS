---
name: service-salesdrone-ios
description: Maintain the salesdrone-ios service. Use when changing its source, tests or delivery. Do not use for work unrelated to this service.
---

# SalesDrone iOS

Use the [build plan](../../IOS-PLAN.md) for the proposed screens and pilot scope. Start each change from the [handoff](continuation.md) and the [catalog](../catalog.json).

- Use the [iOS design skill](../../.agents/skills/ios-hig-design/SKILL.md) and system controls for navigation, sheets and text scaling. Exercise the callback flow on a small phone with VoiceOver and Reduce Transparency.
- Keep the five tabs icon-only with localized spoken names. Use the system TabView on both OS branches and preserve the Search role on iOS 26 and later. When editing tabs, run `testIconOnlyTabsKeepAccessibleNamesAndNavigate` on both branches. On iOS 27, return to Today after changing the system Liquid Glass slider and check that the material updates.
- For release assets, update the layered [SalesDrone icon](../../SalesDrone/AppIcon.icon) and capture the current app in the isolated fictional demo. Follow the [release guide](../../docs/ios-release.md) and [device test record](../../docs/testing.md) before updating the [product landing page](../../site/index.html).
- The native app owns presentation, input, session state and API transport. The existing SalesDrone backend owns membership, lead scope, field configuration, suppression, task ownership and durable writes. Use its [versioned HTTP contract](https://github.com/theharithsa/SalesDrone/blob/2a2cc624a6861ff7068d78e8aab5ad9b1eb7f721/docs/openapi.json).
- Test the prototype with isolated fictional data. At integration, exercise denial, sign-out, stale task versions and a retry after a lost response. Verify committed updates through a second client.
- Use the shared SalesDrone scheme and the commands in the [build guide](../../README.md). Verify the packaged `Info.plist` when updating OneAgent. The app uses the owner's mobile frontend settings and starts usage monitoring by default and honors a saved opt-out before starting OneAgent. The upstream quick-start privacy example is for demonstrations. [Native SDK setup](../../.agents/skills/dt-setup-ios/SKILL.md)
- For a new control, find its action owner, check automatic coverage, and give any uncovered app handler a stable, content-free name. For a new API operation, review the [business event and trace contract](../../docs/observability.md). Test identity restoration, logout and opt-out when changing the Firebase or SDK lifecycle. [Frontend verification](../../.agents/skills/dt-obs-frontends/SKILL.md)


Use the authenticated `/dashboard` totals and coverage flags. Today owns the six metrics and daily work. Workspace compares consecutive weeks of activity. Insights owns breakdowns and drilldowns. Compare weeks only when the API supplies 14 consecutive, valid Gregorian dates in `YYYY-MM-DD` form. Preserve the total for partial data. Exercise malformed dates and a valid leap day with `testTrendRequiresRealCalendarDatesBeforeComparingWeeks`.

Only [RecentReads](../../SalesDrone/Integration/RecentReads.swift) routes may reuse decoded responses. Keep the cache in memory on one validated API client, key on the complete query and type, and invalidate on forced refresh, session or access changes and writes. Leave identity, contact checks, record details and mutations live. Test overlapping reads and stale-response handling with [RecentReadsTests](../../SalesDroneTests/RecentReadsTests.swift).

When the web workspace changes, compare the [deployed revision](https://salesdrone.in/version.json) with the iPhone entry points, server permissions and payloads. Keep Quick navigation and Workspace on the same role checks. Update the [workflow comparison](../../docs/web-and-iphone.md) and [contract checks](../../SalesDroneTests/Web217ParityTests.swift) together.

Read both legacy single products and multiple choices. Preserve retired choices until explicitly removed. Batch score requests in groups of at most 100. A saved-choice rename or import that creates fields can change other records or settings, so preserve the confirmation, revision check and progress UI. Use disposable records for tests. Keep the native email reader free of remote requests and prefer plain text when parsing fails.

Preserve field order, record versions, pagination, role gates and retry keys when changing a native form. Simulator fixture accounts run only in Debug on a simulator with an isolated test suite. For the next physical review, use the [current handoff](continuation.md) and [web and iPhone guide](../../docs/web-and-iphone.md).
