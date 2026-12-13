# SalesDrone iOS monitoring

SalesDrone uses the Dynatrace Mobile SDK and the mobile frontend configured by the project owner. The app’s Info.plist sets `DTXApplicationID`, `DTXBeaconURL`, `DTXUserOptIn`, `DTXStartupLoadBalancing` and `DTXStartupWithGrailEnabled`. Xcode resolves OneAgent through Swift Package Manager. Tenant retention, sampling and access rules are managed in Dynatrace. [iOS setup](https://docs.dynatrace.com/latest/observe/mobile/ios/01-initial-setup) · [Privacy options](https://docs.dynatrace.com/latest/observe/mobile/ios/04-privacy-and-data-collection)

## Consent and identity

The app enables usage monitoring on launch unless the user previously turned it off. An explicit opt-out persists across updates and launches. Open **Usage privacy** from sign-in or account settings to change **Share usage data**. Only publish actions, events and identity once the SDK has applied the preference. Use the authenticated member’s email solely as the RUM user tag. Apply the tag on sign-in and restored authenticated opens. Clear it on logout, account change and withdrawal. The app leaves crash reporting and Session Replay off, including when these features are enabled in the tenant. Restrict event attributes and control names to bounded product vocabulary. Exclude lead names, customer email, search text, note text, filenames, raw URLs, bodies and tokens. [iOS user and session management](https://docs.dynatrace.com/latest/observe/mobile/ios/09-user-and-session)

## API attempts and business events

Build 11 adds bounded operations for the lead directory, personal activity, validation errors, registered devices and index progress. The names are `lead.scores.list`, `activity.summary`, `import.errors.list`, `device.list`, `device.test` and `research.index.status`. Choice renames and import field setup reuse `fields.update`. Check the API response separately from any later background migration, notification receipt or email delivery. Exclude lead IDs, search parameters, file names, choice names, addresses, message text and notification tokens from action names and event attributes.

The mobile event type is `salesdrone.ios.operation.response`. It records a client-observed HTTP response for selected operations, including workspace access, mutations, and dashboard or export requests. The [API telemetry implementation](../SalesDrone/Integration/MobileAPITelemetry.swift) owns the operation names, redacts HTTP URLs and uses the SDK’s W3C context. The backend owns committed outcomes. A retry can produce another response for the same logical write. Use the backend’s committed event ID to count business transactions. [Backend signal contract](https://github.com/theharithsa/SalesDrone/blob/2a2cc624a6861ff7068d78e8aab5ad9b1eb7f721/docs/observability.md)

| Field | Meaning |
| --- | --- |
| `trace_id` | The 32-character hexadecimal W3C trace ID for the outbound API attempt. The backend extracts its parent context from the request. |
| `event.authority` | `client-observed` |
| `operation` | A fixed operation name, for example `workspace.access` |
| `outcome`, `http.response.status_code` | `accepted` for HTTP 2xx, `rejected` for other terminal HTTP responses, with the numeric status |
| `attempt` | Ordinal for the API client’s attempt |
| `error.type` | Bounded error classification on rejection |

An absent trace context, an opt-out or a transport failure can leave a response event absent. When a span is absent, check sampling, OTLP export and tenant access before concluding the request never ran. Native RUM-to-trace navigation also requires the captured mobile HTTP event to carry the backend’s `trace.id`. [Frontend/backend linking](../.agents/skills/dt-obs-frontends/references/frontend-backend-linking.md)

## Verify in Grail

Record the iOS build, device/runtime, UTC test window and expected tap sequence. Use a consented account with access to fictional QA records. In Grail, scope queries with the configured `dt.rum.application.id`. The display name in Experience Vitals is **SalesDrone iOS**, and the observed `frontend.name` in `user.events` is `SalesDrone_iOS`. Exercise sign-in, authenticated reopen, a successful save, a rejected or retried request, then sign-out. Check withdrawal from a previously consented session. Keep email and customer data out of published receipts.

1. In Experience Vitals, select the configured iOS frontend. In Users & Sessions, verify the signed-in test session carries its expected user tag and a later guest session has no inherited tag. Viewing identifiers requires the sensitive RUM field permissions. [Session queries and permissions](../.agents/skills/dt-obs-frontends/references/user-sessions.md)
2. In the same test window, inspect interactions and actions. Compare one tap at a time with the expected control and look for duplicate custom and automatic records. Restrict the query to the test session to exclude other traffic. The SDK supplies raw interactions. App control handlers supply named user actions for activations, route changes and document-picker handoff. The [interaction coverage inventory](ios-interaction-coverage.md) lists the automatic and manual capture paths. Each RUM type has its own record. [Mobile actions](https://docs.dynatrace.com/latest/observe/mobile/ios/10-user-actions)
3. Query the response events, then compare their trace IDs with exported spans. One populated backend span ID identifies a server span from that attempt. For native request navigation, open the corresponding request from the mobile session and inspect its trace link separately.

In the first query, copy the session ID from a matching `user.events` row or Users & Sessions. The business event and RUM row in the pilot used different session-ID representations. The cross-signal join below uses the W3C trace ID.

```dql
fetch user.events, from: -15m
| filter dt.rum.session.id == "<test-session-id>"
| filter characteristics.has_user_action or characteristics.has_user_interaction
| fields start_time, user_action.name, ui_element.custom_name, ui_element.name, interaction.type, view.name, trace.id
| sort start_time asc
```

The join keeps mobile response events even if the API span cannot be found in the selected window. The event's string trace ID is converted to the native trace field type.

```dql
fetch bizevents, from: -15m
| filter event.type == "salesdrone.ios.operation.response"
| fields timestamp, operation, outcome, attempt, http.response.status_code, trace_id,
    trace_key = toUid(trace_id)
| join [
    fetch spans, from: -15m
    | filter service.name == "salesdrone-api"
    | fields trace_key = trace.id, span.id, span.name
  ], on: {trace_key}, kind: leftOuter, fields: {span.id, span.name}
| sort timestamp desc
| limit 100
```

Record the query window, build, safe operation, matching trace and span IDs, and the observed interaction or action. Keep local simulator evidence, beacon acceptance, searchable Grail events and verified trace links as distinct receipts. [dt-obs evidence guidance](../.agents/skills/dt-obs/references/verification.md)

## Build 9 workspace signals

The native client classifies company lookup, batch updates, email, reminder corrections, imports, team and admin requests by route template. The client response carries the attempt's trace ID. Dynamic identifiers, field values, email content, push tokens and personal access tokens stay out of the event. The simulator interaction audit inspects the instrumented Swift and the app's explicit route binding. Tenant delivery for these new flows is a separate signed-device check. [Operation definitions](../SalesDrone/Integration/MobileAPITelemetry.swift) · [Interaction audit](../scripts/check-ios-interactions.py)

## Verified in the tenant

On 12 December 2026, five identity-change events from build 7 on the physical iPhone Air matched the email returned by the authenticated workspace profile. One followed Google sign-in and four followed restored opens. The finalized tagged user-session record matched as well. The check compared salted digests and returned aggregate counts. The interval from sign-out until the next sign-in tag contained eleven events and zero identity-change records. On build 8, the normal signed app cold-started at 09:14:38 UTC. The first tag matched the same member email 1.01 seconds later. Both identity updates in that launch window matched, with zero Google sign-in taps.

After the physical iPhone Air launched build 3 on 12 December 2026, the SalesDrone_iOS frontend returned 52 RUM events, including 10 actions, in a query starting at 05:25 UTC. The phone was running iOS 27.2.1 and had no saved usage-sharing choice. All three mobile API response business events in the verification query matched both a native HTTP trace and a `salesdrone-api` span by trace ID.

On 11 December 2026 the iPhone 16 simulator made a read-only workspace request. At 18:15:09.771 UTC the second attempt returned HTTP 401. The query above matched its rejected `workspace.access` business event to the `salesdrone-api` span using the event’s `trace_id`. The same trace contained the ingress spans `GET /api/*` and `api.forward`. The first attempt produced a native RUM HTTP event whose trace matched its own API span. Authenticated CRM writes were outside that test. [QA ledger](../qa/evidence.json)

On iPhone 15 running iOS 17.5, the initial demo walkthrough at 18:21–18:23 UTC returned ten touch interactions and two user actions. Grail showed the manual `Navigate back` action and an automatic tab-button action. Several touches carried generic UIKit view names, including `UIView`. A later query found the route action `Open team activity` at 18:22:52.721 UTC. The baseline still lacked product labels for Log call and Cancel. [Interaction inventory](ios-interaction-coverage.md)

On 11 December 2026, one iPhone 15 simulator session on iOS 17.5 returned all nine expected post-consent user actions in order from 18:54:24.591 to 18:54:31.410 UTC. Each appeared once in `user.events`: `Done`, `Try demo`, `Open next call`, `Log call`, `Schedule a follow-up`, `Cancel`, `Navigate back`, `Select Workspace tab` and `Open team activity`. The test used fictional demo data. Build-time evidence for the other controls is in the [interaction inventory](ios-interaction-coverage.md).

On iPhone 16, a controlled SDK test used a reserved test email after opt-in. At 18:55:57.720 UTC on 11 December 2026, the iOS identity-change record in Grail matched the expected address. The query filtered `characteristics.has_user_identifier` and returned a boolean comparison against `user.identifier`, keeping the field value out of the result. The same run produced the named action `Verify QA email tag`. This verifies SDK delivery for the fixture identity. The live member check is recorded above.

The iPhone 15 then switched off sharing and relaunched. The same Grail query counted three matching actions for the opted-in `Open next call`, `Log call` and `Cancel` sequence. It returned zero matching actions for the repeat from 18:58:59 through 18:59:10 UTC on 11 December 2026.
