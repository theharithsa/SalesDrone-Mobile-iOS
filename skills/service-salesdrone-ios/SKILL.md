---
name: service-salesdrone-ios
description: Maintain the salesdrone-ios service. Use when changing its source, tests or delivery. Do not use for work unrelated to this service.
---

# SalesDrone iOS

Use the [build plan](../../IOS-PLAN.md) for the proposed screens and pilot scope. Start each change from the [handoff](continuation.md) and the [catalog](../catalog.json).

- Use the [iOS design skill](../../.agents/skills/ios-hig-design/SKILL.md) and system controls for navigation, sheets and text scaling. Exercise the callback flow on a small phone with VoiceOver and Reduce Transparency.
- The native app owns presentation, input, session state and API transport. The existing SalesDrone backend owns membership, lead scope, field configuration, suppression, task ownership and durable writes. Use its [versioned HTTP contract](https://github.com/theharithsa/SalesDrone/blob/2a2cc624a6861ff7068d78e8aab5ad9b1eb7f721/docs/openapi.json).
- Test the prototype with isolated fictional data. At integration, exercise denial, sign-out, stale task versions and a retry after a lost response. Verify committed updates through a second client.
- Follow the [observability plan](../../docs/observability.md) when adding native signals. Record actual Xcode entrypoints, build commands, signing configuration and device evidence when the first target exists.
