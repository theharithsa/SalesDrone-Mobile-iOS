# SalesDrone iOS observability plan

The native pilot covers a signed-in rep opening a callback, recording a call and scheduling a reminder. The existing SalesDrone API owns permissions, writes and durable business events. The iOS client can measure the rep's wait and the result it displays. [Existing backend signal contract](https://github.com/theharithsa/SalesDrone/blob/2a2cc624a6861ff7068d78e8aab5ad9b1eb7f721/docs/observability.md)

| Journey | Proposed client signal | Verification in the pilot |
| --- | --- | --- |
| Open Today or a lead | Duration from request to rendered content, operation name, success or bounded error code | Try an empty workspace, an assigned-only member and a revoked session. Verify the UI on each outcome. |
| Log call and set follow-up | Save duration and result per attempt. Preserve the logical write identity on retry. | Interrupt a synthetic save after dispatch. Retry, refresh the web record and verify one call and one reminder. Confirm durable events using backend evidence. |
| Complete or reschedule | Operation, duration, conflict or successful response | Change the same task on the web and verify that the iPhone surfaces the stale version. Confirm the final due time with the current server record. |

## Before enabling collection

Select a supported native mobile integration, confirm the target Dynatrace environment and agree on consent, retention and sampling. Keep Session Replay off. Use bounded operation, result, environment and app-version dimensions. Exclude contact details, email identity, note text, task titles, raw URLs and tokens. Keep exporter credentials server-side. Reuse the backend's existing committed events and correlate only where the chosen integration actually propagates context. Telemetry failures must allow successful saves to finish normally.

## Evidence

Record the issue, checked commit, CI run and signed TestFlight build for the pilot. Use fictional records for device checks. Record SDK output, successful ingestion, tenant query results and an observed mobile-to-backend link individually as each is verified. Native collection, ingestion and tenant verification are pending. [dt-obs verification guide](../.agents/skills/dt-obs/references/verification.md)
