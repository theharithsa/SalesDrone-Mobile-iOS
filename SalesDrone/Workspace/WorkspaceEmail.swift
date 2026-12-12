import Dynatrace
import SwiftUI

struct EmailInbox: View {
    var leadID: String?
    @EnvironmentObject private var session: AppSession
    @State private var folder = "all"
    @State private var revision = 0
    @State private var composing = false
    var body: some View {
        List {
            if session.profile?.emailBeta == true {
                if leadID == nil {
                    Picker("Folder", selection: $folder.trackingSelection("Folder")) {
                        ForEach(session.isAdmin ? ["all", "unread", "sent", "unlinked"] : ["all", "unread", "sent"], id: \.self) {
                            Text($0.capitalized).tag($0)
                        }
                    }.withCustomInstrumentationConfig(.useControlName("Folder"), .doNotReportStateVariable)
                }
                CRMCollection(
                    path: "/email/threads",
                    query: leadID.map { [.init(name: "leadId", value: $0)] } ?? [.init(name: "filter", value: folder)],
                    revision: revision, empty: "No conversations", allowLimit: false
                ) { row in
                    NavigationLink {
                        EmailConversation(id: row["id"].string) { revision += 1 }
                    } label: {
                        VStack(alignment: .leading) {
                            Text(row["subject"].string).fontWeight(row["unread"].enabled ? .bold : .regular)
                            Text(row["correspondent"].string).font(.caption).foregroundStyle(.secondary)
                        }
                    }.withCustomInstrumentationConfig(.useControlName("Open email"), .doNotReportStateVariable)
                }
            }
        }.navigationTitle("Email")
            .toolbar {
                if session.profile?.emailBeta == true && session.can("leads:edit") {
                    Button {
                        MobileTelemetry.action("Select email")
                        composing = true
                    } label: {
                        Label("Compose", systemImage: "square.and.pencil")
                    }.withCustomInstrumentationConfig(.useControlName("Select email"), .doNotReportStateVariable)
                }
            }
            .sheet(isPresented: $composing) {
                NavigationStack {
                    EmailComposer(leadID: leadID) {
                        revision += 1
                        composing = false
                    }
                }
            }
    }
}

private struct EmailConversation: View {
    let id: String
    let changed: () -> Void
    @EnvironmentObject private var session: AppSession
    @Environment(\.dismiss) private var dismiss
    @State private var data: CRMValue = .null
    @State private var messages: [CRMValue] = []
    @State private var cursor: String?
    @State private var error: String?
    @State private var replying = false
    @State private var busy = false
    var body: some View {
        List {
            if data != .null {
                Text(data["subject"].string).font(.headline)
                if case .object = data["lead"] {
                    WorkspaceDirectoryLink(route: .lead(data["lead"]["id"].string)) { Text(data["lead"]["name"].string) }
                }
                ForEach(messages, id: \.self) { message in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(message["direction"].string == "inbound" ? "Received" : "Sent").font(.caption)
                        Text(verbatim: message["body"].string).textSelection(.enabled)
                        Text(message["state"].string).foregroundStyle(.secondary)
                    }
                }
                if let cursor {
                    Button("Older messages") {
                        MobileTelemetry.action("Older messages")
                        Task { await load(after: cursor) }
                    }.withCustomInstrumentationConfig(.useControlName("Older messages"), .doNotReportStateVariable)
                }
                if data["canSend"].enabled {
                    Button("Reply") {
                        MobileTelemetry.action("Reply")
                        replying = true
                    }.withCustomInstrumentationConfig(.useControlName("Reply"), .doNotReportStateVariable)
                }
                if session.isAdmin {
                    NavigationLink("Manage conversation") {
                        EmailThreadManagement(thread: data) { deleted in
                            changed()
                            if deleted { dismiss() } else { Task { await load(after: nil) } }
                        }
                    }.withCustomInstrumentationConfig(.useControlName("Manage email conversation"), .doNotReportStateVariable)
                }
            } else if busy {
                ProgressView()
            }
            if let error {
                Text(error)
                Button("Retry") {
                    MobileTelemetry.action("Retry")
                    Task { await load(after: cursor) }
                }.withCustomInstrumentationConfig(.useControlName("Retry"), .doNotReportStateVariable)
            }
        }.navigationTitle("Conversation").task(id: id) { await load(after: nil) }
            .sheet(isPresented: $replying) {
                NavigationStack {
                    EmailComposer(reply: data) {
                        replying = false
                        changed()
                        Task { await load(after: nil) }
                    }
                }
            }
    }
    private func load(after: String?) async {
        guard !busy, let api = session.api else { return }
        busy = true
        error = nil
        defer { busy = false }
        do {
            let path = "/email/threads/" + id
            let response: CRMValue = try await api.request(path, query: after.map { [.init(name: "cursor", value: $0)] } ?? [])
            try Task.checkCancellation()
            guard after == nil || response["nextCursor"].string != after else { throw RepIssue.badPage }
            if after == nil {
                data = response
                messages = response["messages"].entries
            } else {
                let known = Set(messages.map { $0["id"].string })
                messages += response["messages"].entries.filter { !known.contains($0["id"].string) }
            }
            cursor = response["nextCursor"].string.isEmpty ? nil : response["nextCursor"].string
            if after == nil, response["unread"].enabled {
                let _: APIEmpty = try await api.request(
                    path + "/read", method: "PATCH", body: ["latestMessageId": response["latestMessageId"].string])
                changed()
            }
        } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
    }
}

private struct EmailThreadManagement: View {
    let thread: CRMValue
    let completed: (Bool) -> Void
    @EnvironmentObject private var session: AppSession
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var selected: CRMValue?
    @State private var confirm = ""
    @State private var suggestion: CRMValue?
    @State private var error: String?
    private var path: String { "/email/threads/" + thread["id"].string }

    var body: some View {
        Form {
            Section("Linked lead") {
                let target = selected ?? thread["lead"]
                Text(target == .null ? "No linked lead" : target["name"].string)
                if let suggestion {
                    Button("Use suggested lead") {
                        MobileTelemetry.action("Use suggested email lead")
                        selected = suggestion
                    }.withCustomInstrumentationConfig(.useControlName("Use suggested email lead"), .doNotReportStateVariable)
                    Text(suggestion["name"].string).font(.caption)
                }
                TextField("Find a lead", text: $search).trackInputFocus("Find email lead link")
                if !search.isEmpty {
                    CRMCollection(path: "/leads", query: [.init(name: "search", value: search), .init(name: "field", value: "all")]) {
                        lead in
                        Button(lead["name"].string) {
                            MobileTelemetry.action("Choose lead for conversation")
                            selected = lead
                        }.withCustomInstrumentationConfig(.useControlName("Choose lead for conversation"), .doNotReportStateVariable)
                    }
                }
                if target != .null {
                    Button("Remove lead link") {
                        MobileTelemetry.action("Remove email lead link")
                        selected = .null
                    }.withCustomInstrumentationConfig(.useControlName("Remove email lead link"), .doNotReportStateVariable)
                }
                CRMAction(
                    "Save lead link", path: path + "/lead", method: "PATCH",
                    payload: .object(["expectedVersion": thread["version"], "leadId": target["id"]]), confirms: true, keyed: false
                ) { _ in
                    dismiss()
                    completed(false)
                }.disabled(selected == nil || target["id"] == thread["lead"]["id"])
            }
            Section("Delete conversation") {
                TextField("Type DELETE to confirm", text: $confirm).textInputAutocapitalization(.characters).autocorrectionDisabled()
                    .trackInputFocus("Confirm email conversation deletion")
                CRMAction(
                    "Delete conversation", path: path, method: "DELETE",
                    payload: .object(["expectedVersion": thread["version"], "confirmation": .text(confirm)]), confirms: true,
                    keyed: false
                ) { _ in
                    dismiss()
                    completed(true)
                }.disabled(confirm != "DELETE")
            }
            if let error { Text(error) }
        }.navigationTitle("Manage conversation")
            .task {
                guard thread["lead"] == .null, let api = session.api else { return }
                do {
                    let result: CRMValue = try await api.request(path + "/match")
                    try Task.checkCancellation()
                    suggestion = result["lead"] == .null ? nil : result["lead"]
                } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
            }
    }
}

private struct EmailComposer: View {
    var leadID: String?
    var reply: CRMValue?
    let done: () -> Void
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var rep: RepStore
    @State private var selected = ""
    @State private var name = ""
    @State private var search = ""
    @State private var subject = ""
    @State private var message = ""
    var body: some View {
        Form {
            if reply == nil {
                if let id = leadID {
                    Text(rep.lead(id)?.displayName ?? "Selected lead")
                } else {
                    Section("To") {
                        if !selected.isEmpty { LabeledContent("Lead", value: name) }
                        TextField("Find a lead", text: $search).trackInputFocus("Focus email input")
                        CRMCollection(
                            path: "/leads",
                            query: search.isEmpty ? [] : [.init(name: "search", value: search), .init(name: "field", value: "all")]
                        ) { row in
                            Button(row["name"].string) {
                                MobileTelemetry.action("Select email")
                                selected = row["id"].string
                                name = row["name"].string
                            }.withCustomInstrumentationConfig(.useControlName("Select email"), .doNotReportStateVariable)
                        }
                    }
                }
                TextField("Subject", text: $subject).trackInputFocus("Focus email input")
            }
            TextField("Message", text: $message, axis: .vertical).trackInputFocus("Focus email input").lineLimit(4...15)
                .trackInputFocus("Focus email message")
            let path = reply.map { "/email/threads/" + $0["id"].string + "/replies" } ?? "/email/threads"
            let payload: CRMValue =
                reply.map { .object(["expectedVersion": $0["version"], "body": .text(message)]) }
                ?? .object(["leadId": .text(leadID ?? selected), "subject": .text(subject), "body": .text(message)])
            CRMAction("Send email", path: path, payload: payload, confirms: true) { _ in done() }
                .disabled(
                    message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || message.count > 16000
                        || (reply == nil && ((leadID ?? selected).isEmpty || subject.isEmpty || subject.count > 180)))
        }.navigationTitle(reply == nil ? "New email" : "Reply")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        MobileTelemetry.action("Cancel")
                        dismiss()
                    }.withCustomInstrumentationConfig(.useControlName("Cancel"), .doNotReportStateVariable)
                }
            }
    }
}

struct EmailDeliverySettings: View {
    @State private var template = "test"
    @State private var preview: CRMValue?
    @State private var revision = 0
    var body: some View {
        Form {
            Section("Templates") {
                Picker("Template", selection: $template.trackingSelection("Template")) {
                    ForEach(
                        [
                            "invitation", "access_ready", "lead_assigned", "lead_converted", "lead_failed", "task_assigned",
                            "task_completed", "task_rescheduled", "task_reopened", "daily", "weekly", "release", "test",
                        ], id: \.self
                    ) { Text(LeadCriteria.label($0.replacingOccurrences(of: "_", with: " "))).tag($0) }
                }.withCustomInstrumentationConfig(.useControlName("Template"), .doNotReportStateVariable)
                CRMAction("Preview template", path: "/email/preview", payload: .object(["template": .text(template)]), keyed: false) {
                    preview = $0
                }
                if let preview {
                    Text(preview["subject"].string).font(.headline)
                    Text(verbatim: preview["text"].string)
                }
                CRMAction(
                    "Send test to my account", path: "/email/test", payload: .object(["template": .text(template)]), confirms: true
                ) { _ in revision += 1 }
            }
            Section("Delivery history") {
                CRMCollection(path: "/email/deliveries", revision: revision) { row in
                    LabeledContent(LeadCriteria.label(row["event"].string), value: row["state"].string)
                    if !row["reason"].string.isEmpty { Text(row["reason"].string).font(.footnote) }
                }
            }
        }.navigationTitle("Templates and delivery")
    }
}
