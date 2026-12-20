---
name: project-testing
description: Choose and run risk-based checks for project and service changes. Use when verifying a candidate or reproducing a behavior in a controlled test. Do not use to approve production promotion.
---

# Project Testing

- Read the service prerequisites and real test commands. [Service context](../../.agents/skills/app-launchpad/references/services.md).
- Choose unit/API/integration/browser/telemetry/release coverage for risk. [Test contract](../../.agents/skills/app-launchpad/references/testing.md).
- Record actual revision, execution, results and safe artifacts. [Evidence](../../.agents/skills/app-launchpad/references/evidence.md).
- For this foundation run `sh scripts/check.sh`; app checks are separate. [Local tooling](../../docs/testing.md).
- Record one expected failure or denied case beside the success case. Keep skipped or missing checks visible.
- For iOS monitoring changes, exercise default-on startup with no saved choice, persistent opt-out and re-enablement, a restored member, sign-out, one API retry and each changed control. Check app behavior with collection disabled. Use the [mobile verification queries](../../docs/observability.md) when validating records in the tenant. Keep simulator results and Grail query receipts identifiable by source.
