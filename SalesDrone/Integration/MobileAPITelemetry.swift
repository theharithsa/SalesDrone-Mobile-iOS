import Dynatrace
import Foundation

/// A mobile observation of an HTTP response. The API's committed outbox owns domain events.
struct MobileAPITelemetry {
    struct Trace {
        let traceparent: String
        let tracestate: String
    }

    struct Observation {
        let operation: String
        let trace: Trace
        let traceID: String
        let generation: UInt
    }

    static let eventType = "salesdrone.ios.operation.response"
    let consentGeneration: @MainActor () -> UInt?
    let generateTrace: @MainActor () -> Trace?
    let sendEvent: @MainActor ([String: Any]) -> Void

    static let live = Self(
        consentGeneration: { MobileTelemetry.isCollectionEnabled ? MobileTelemetry.collectionGeneration : nil },
        generateTrace: {
            guard let context = Dynatrace.generateTraceContext(nil, tracestate: nil) else { return nil }
            return Trace(traceparent: context.traceparent, tracestate: context.tracestate)
        },
        sendEvent: { Dynatrace.sendBizEvent(withType: eventType, attributes: $0) }
    )

    @MainActor func begin(_ operation: String?) -> Observation? {
        guard let operation, let generation = consentGeneration(), let trace = generateTrace() else { return nil }
        // The backend accepts W3C version 00. Take the ID from the exact carrier we send.
        guard trace.traceparent.range(of: #"^00-(?!0{32}-)[a-f0-9]{32}-(?!0{16}-)[a-f0-9]{16}-[a-f0-9]{2}\z"#,
                                      options: .regularExpression) != nil else { return nil }
        let traceID = String(trace.traceparent.dropFirst(3).prefix(32))
        return Observation(operation: operation, trace: trace, traceID: traceID, generation: generation)
    }

    @MainActor func finish(_ observation: Observation?, status: Int, attempt: Int, errorCode: String? = nil) {
        // sendBizEvent can send while OneAgent's collection level is off. Recheck after the await,
        // including withdrawal followed by reconsent or an account switch during the request.
        guard let observation, consentGeneration() == observation.generation else { return }
        let accepted = (200..<300).contains(status)
        var fields: [String: Any] = [
            "event.authority": "client-observed",
            "operation": observation.operation,
            "outcome": accepted ? "accepted" : "rejected",
            "http.response.status_code": status,
            "attempt": attempt,
            "trace_id": observation.traceID
        ]
        if !accepted {
            fields["error.type"] = errorCode.flatMap { Self.reportableErrors.contains($0) ? $0 : nil } ?? "APPLICATION_ERROR"
        }
        sendEvent(fields)
    }

    // Only known backend codes are safe here. Messages and unknown values may carry customer data.
    private static let reportableErrors: Set<String> = [
        "UNAUTHENTICATED", "APP_CHECK", "DEMO_ONLY", "FORBIDDEN", "CAPABILITY", "SCOPE",
        "STALE_VERSION", "NOT_FOUND", "ARCHIVED", "DUPLICATE", "RATE_LIMIT", "IDEMPOTENCY_CONFLICT",
        "FILE_CONFLICT", "FILE_TYPE", "FILE_SIZE", "RESET_ACTIVE", "AI_UNAVAILABLE", "INTERNAL"
    ]

    /// The SDK's automatic URLSession instrumentation preserves an existing valid traceparent.
    /// Other endpoints retain automatic RUM without producing an extra business response event.
    static func operation(method: String, path: String) -> String? {
        let segments = path.split(separator: "/")
        return operations.first { $0.method == method && matches(segments, $0.path) }?.name
    }

    private static let operations: [(method: String, path: String, name: String)] = [
        ("GET", "/dashboard", "dashboard.read"),
        ("GET", "/companies", "companies.list"),
        ("POST", "/leads/batch/preview", "lead.batch.preview"),
        ("POST", "/leads/batch", "lead.batch.apply"),
        ("PATCH", "/leads/:id/assignment", "lead.assign"),
        ("POST", "/leads/:id/score/refresh", "lead.score.refresh"),
        ("POST", "/activities/:id/corrections", "activity.correct"),
        ("PATCH", "/activities/:id/automatic-reminder", "activity.reminder.update"),
        ("DELETE", "/leads/:id/attachments/:id", "attachment.delete"),
        ("PATCH", "/leads/:id/tasks/:id/assignment", "task.assign"),
        ("DELETE", "/tasks/:id", "task.delete"),
        ("GET", "/lead-scores", "lead.scores.list"),
        ("GET", "/summary", "activity.summary"),
        ("GET", "/lead-assistant/index", "research.index.status"),
        ("GET", "/imports/:id/errors", "import.errors.list"),
        ("GET", "/devices", "device.list"),
        ("POST", "/devices/:id/test", "device.test"),
        ("POST", "/devices", "device.register"),
        ("DELETE", "/devices/:id", "device.unregister"),
        ("PATCH", "/email/preferences", "email.preferences.update"),
        ("PATCH", "/email/settings", "email.policy.update"),
        ("PATCH", "/email/beta/settings", "email.pilot.update"),
        ("POST", "/email/threads", "email.compose"),
        ("POST", "/email/threads/:id/replies", "email.reply"),
        ("GET", "/email/threads/:id/match", "email.lead.match"),
        ("PATCH", "/email/threads/:id/lead", "email.lead.update"),
        ("DELETE", "/email/threads/:id", "email.delete"),
        ("PATCH", "/email/threads/:id/read", "email.read"),
        ("POST", "/email/test", "email.test"),
        ("POST", "/email/preview", "email.preview"),
        ("POST", "/lead-assistant/requests/:id/cancel", "assistant.question.cancel"),
        ("DELETE", "/lead-assistant/conversations/:id", "assistant.conversation.delete"),
        ("POST", "/lead-hygiene/scans/:id/summary", "hygiene.explain"),
        ("DELETE", "/lead-hygiene/scans/:id", "hygiene.delete"),
        ("POST", "/invitations", "member.invite"),
        ("DELETE", "/invitations/:id", "member.invitation.revoke"),
        ("POST", "/email/invitations/:id/resend", "member.invitation.resend"),
        ("PATCH", "/members/:id", "member.update"),
        ("PATCH", "/field-options", "fields.update"),
        ("PATCH", "/scoring-settings", "scoring.update"),
        ("PATCH", "/ai-settings", "insights.update"),
        ("PATCH", "/lead-research-settings", "research.update"),
        ("POST", "/lead-assistant/index", "research.index.rebuild"),
        ("DELETE", "/imports/:id", "import.delete"),
        ("POST", "/personal-access-tokens", "token.create"),
        ("DELETE", "/personal-access-tokens/:id", "token.revoke"),
        ("POST", "/lead-data-reset/preview", "reset.preview"),
        ("POST", "/lead-data-reset", "reset.confirm"),
        ("POST", "/lead-data-reset/:id/resume", "reset.resume"),
        ("GET", "/me", "workspace.access"),
        ("PATCH", "/me", "preferences.update"),
        ("POST", "/invitations/:id/accept", "invitation.accept"),
        ("POST", "/leads", "lead.create"),
        ("POST", "/leads/export", "leads.export.page"),
        ("PATCH", "/leads/:id", "lead.update"),
        ("POST", "/leads/:id/activities", "lead.activity.add"),
        ("POST", "/leads/:id/archive", "lead.archive"),
        ("POST", "/leads/:id/restore", "lead.restore"),
        ("POST", "/leads/:id/attachments", "attachment.reserve"),
        ("PUT", "/leads/:id/attachments/:id/content", "attachment.upload"),
        ("POST", "/tasks", "task.create"),
        ("PATCH", "/tasks/:id", "task.update"),
        ("PATCH", "/leads/:id/tasks/:id", "task.update"),
        ("POST", "/dashboard/insights", "dashboard.insights"),
        ("PATCH", "/notifications/:id", "notification.update"),
        ("PATCH", "/workspace-settings", "workspace.settings.update"),
        ("POST", "/imports/preview", "import.preview"),
        ("PATCH", "/imports/:id/rows/:id", "import.row.update"),
        ("POST", "/imports/:id/plan", "import.plan"),
        ("POST", "/imports/:id/review", "import.review"),
        ("POST", "/imports/:id/refresh", "import.refresh"),
        ("POST", "/imports/:id/commit", "import.commit"),
        ("POST", "/lead-assistant/conversations", "assistant.conversation.create"),
        ("POST", "/lead-assistant/conversations/:id/questions", "assistant.question.submit"),
        ("POST", "/lead-hygiene/scans", "hygiene.scan.request")
    ]

    private static func matches(_ segments: [Substring], _ template: String) -> Bool {
        let expected = template.split(separator: "/")
        return expected.count == segments.count && zip(expected, segments).allSatisfy { $0 == ":id" || $0 == $1 }
    }

    // The modifier runs on SDK queues. It reads immutable route patterns only.
    @MainActor static func installURLRedaction() {
        _ = Dynatrace.addEventModifier { event in
            if let rawURL = event.fields["url.full"] as? String {
                event.fields["url.full"] = redactedURL(rawURL)
            }
            return event
        }
    }

    static func redactedURL(_ raw: String) -> String {
        guard let url = URLComponents(string: raw), let scheme = url.scheme?.lowercased(),
              ["http", "https"].contains(scheme), let host = url.host else { return "https://redacted.invalid/" }
        var result = URLComponents()
        result.scheme = scheme
        result.host = host
        result.path = "/"
        let segments = url.percentEncodedPath.split(separator: "/")
        if host.hasSuffix(".firebaseapp.com"), segments.starts(with: ["api", "v1"]) {
            let route = Array(segments.dropFirst(2))
            let template = apiRouteTemplates.first { matches(route, $0) }
            result.path = "/api/v1" + (template ?? "")
        }
        return result.string ?? "https://redacted.invalid/"
    }

    private static let apiRouteTemplates = operations.map(\.path) + [
        "/archived-leads", "/dashboard", "/field-options", "/imports", "/imports/:id",
        "/imports/:id/rows", "/lead-assistant/conversations/:id/messages", "/lead-assistant/requests/:id",
        "/lead-data-reset", "/lead-hygiene/scans/:id/findings", "/leads/:id/attachments/:id",
        "/leads/:id/journey", "/leads/:id/tasks", "/members", "/notifications", "/personal-access-tokens",
        "/scoring-settings", "/team"
    ]
}
