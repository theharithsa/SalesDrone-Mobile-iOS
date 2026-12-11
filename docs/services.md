# Service inventory

The machine-readable architecture inventory is [catalog.json](../skills/catalog.json) → `services`. The native salesdrone-ios service owns the SwiftUI target, sign-in, HTTP client, and demo workspace. Foundation-tooling owns repository checks. The existing SalesDrone backend lives in its own repository.

Use the [service ownership and continuation contract](../.agents/skills/app-launchpad/references/services.md), [catalog schema](../schemas/catalog.schema.json) and [synthetic service example](../examples/web/service-skill.md). Review inventory completeness against actual source/runtime/deployment boundaries; automated validation covers declared mappings only.
