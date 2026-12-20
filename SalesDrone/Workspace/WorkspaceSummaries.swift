import Dynatrace
import SwiftUI

struct PersonalSummary: View {
    @EnvironmentObject private var session: AppSession

    private struct Summary: Decodable {
        let total, newLeads, calls, connected, due: Int
        let period: String
    }

    var body: some View {
        WorkspaceLoad(load: {
            guard session.can("leads:read"), let api = session.api else { throw WorkspaceIssue.offline }
            let result: Summary = try await api.request("/summary")
            return result
        }) { summary in
            List {
                Section("Leads within your access") {
                    LabeledContent("Active leads", value: String(summary.total))
                    LabeledContent("In the New stage", value: String(summary.newLeads))
                }
                Section("My calls · " + summary.period) {
                    LabeledContent("Logged", value: String(summary.calls))
                    LabeledContent("Connected", value: String(summary.connected))
                }
                Section("My tasks") {
                    LabeledContent("Due now or overdue", value: String(summary.due))
                }
            }
        }.navigationTitle("My activity")
    }
}

struct KnowledgeIndex: View {
    @EnvironmentObject private var session: AppSession
    @State private var revision = 0

    private struct Status: Decodable {
        let enabled, canManage: Bool
        let status, note: String
        let scanned, pending, failed: Int?
    }

    var body: some View {
        WorkspaceLoad(revision: revision, load: {
            guard let api = session.api, session.can("assistant:query") else { throw WorkspaceIssue.offline }
            let state: Status = try await api.request("/lead-assistant/index")
            return state
        }) { state in
            List {
                Section("Indexing") {
                    LabeledContent("Status", value: state.enabled ? LeadCriteria.label(state.status) : "Disabled")
                    Text(state.note).foregroundStyle(.secondary)
                }
                if state.canManage && session.isAdmin {
                    Section {
                        if let scanned = state.scanned { LabeledContent("Scanned", value: String(scanned)) }
                        if let pending = state.pending { LabeledContent("Pending", value: String(pending)) }
                        if let failed = state.failed { LabeledContent("Failed", value: String(failed)) }
                        if session.can("members:write") && state.enabled {
                            CRMAction("Rebuild knowledge index", path: "/lead-assistant/index", payload: .object([:]), confirms: true) { _ in
                                revision += 1
                            }
                        }
                    } footer: { Text("Rebuilding uses the configured AI provider and may incur usage charges.") }
                }
            }
        }.navigationTitle("Knowledge index")
    }
}
