---
name: project-observability
description: Maintain Dynatrace runtime and delivery instrumentation. Use when adding or verifying signals for a project change. Do not use for standalone exploratory queries.
---

# Project Observability

- Read the actual service identity, initialization and recovery paths. [Service context](../../.agents/skills/app-launchpad/references/services.md).
- Apply Dynatrace RUM, OTel, durable events and SDLC contracts. [Signal contract](../../.agents/skills/app-launchpad/references/observability.md).
- Verify each applicable signal at the authorized destination. [Evidence authority](../../.agents/skills/app-launchpad/references/evidence.md).
- List the selected signal owner for each service and verify the actual ingest destination and evidence with dt-obs.
- For SalesDrone mobile monitoring, use the native [iOS setup skill](../../.agents/skills/dt-setup-ios/SKILL.md) for the package and the [frontends skill](../../.agents/skills/dt-obs-frontends/SKILL.md) for Grail. Read the [iOS signal contract and queries](../../docs/observability.md) before changing action names, identity, consent or trace propagation.
- Test a click through to its API response. Check the RUM action, client business event and backend span independently. Record the UTC window and matched IDs when Grail returns them. Keep member email in the RUM session tag only while usage sharing is enabled.


For native workspace features, verify the SDK-generated controls and route binding with the interaction audit after building. Match the bounded operation for a selected workflow to the backend span using the attempt's trace ID. Keep email bodies, criteria, device tokens, credentials and CRM field values out of action names and business events. [Operation map](../../SalesDrone/Integration/MobileAPITelemetry.swift)

For the [web workflow checks](../../docs/testing.md#build-11-workflow-checks), inspect the names of score batches, device tests, import errors, activity summaries and index status calls. Keep selected choices, column headers, device identifiers, mail links and query text out of names. Run `python3 scripts/check-ios-interactions.py` after a build. Record generated coverage separately from confirmed tenant events.
