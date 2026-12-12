import Dynatrace
import SwiftUI

struct LeadAttributes: View {
    let lead: RepLead
    var readOnly = false
    @EnvironmentObject private var rep: RepStore
    @EnvironmentObject private var session: AppSession
    var body: some View {
        let hidden = Set(rep.fieldConfig?.hiddenFields ?? [])
        let custom = rep.fieldConfig?.customFields?.filter { !$0.deleted } ?? []
        let available =
            [
                "source", "location", "zone", "enquiryDate", "initialDiscussion", "legacyStatus", "jobTitle", "website", "followUp1",
                "followUp2", "followUp3", "followUp4", "comments",
            ] + custom.map(\.id)
        let order = RepFields.ordered(available, by: rep.fieldConfig?.fieldOrder)
        VStack(alignment: .leading, spacing: 12) {
            if !hidden.contains("email"), !lead.email.isEmpty, var url = URLComponents(string: "mailto:") {
                let href: URL? = {
                    url.path = lead.email
                    return url.url
                }()
                if let href { Link(lead.email, destination: href) }
            }
            ForEach(
                order.filter { !hidden.contains($0) && !["name", "company", "phone", "email", "stage", "assignedToUid"].contains($0) },
                id: \.self
            ) { key in
                let value = LeadCriteria.values(lead, key).joined(separator: ", ")
                if !value.isEmpty {
                    LabeledContent(
                        custom.first { $0.id == key }?.label ?? rep.fieldConfig?.labels?[key] ?? LeadCriteria.label(key), value: value)
                }
            }
            if !readOnly {
                if session.can("leads:edit") {
                    NavigationLink("Contact restrictions and ownership") { ContactManagement(lead: lead) }
                        .withCustomInstrumentationConfig(
                            .useControlName("Contact restrictions and ownership"), .doNotReportStateVariable)
                }
                if session.mode == .demo || session.profile?.member?.leadFeatureAccess?.intelligence == true {
                    NavigationLink("Lead score and evidence") { LeadScoreView(lead: lead) }.withCustomInstrumentationConfig(
                        .useControlName("Lead score and evidence"), .doNotReportStateVariable)
                }
                if session.profile?.emailBeta == true {
                    NavigationLink("Email history") { EmailInbox(leadID: lead.id) }.withCustomInstrumentationConfig(
                        .useControlName("Email history"), .doNotReportStateVariable)
                }
            }
        }
    }
}

private struct LeadScoreView: View {
    let lead: RepLead
    @EnvironmentObject private var session: AppSession
    @State private var revision = 0
    var body: some View {
        WorkspaceLoad(
            revision: revision,
            load: {
                guard let api = session.api else { return CRMValue.object(["status": .text("Unscored")]) }
                let score: CRMValue = try await api.request("/leads/" + lead.id + "/score")
                return score
            }
        ) { score in
            List {
                LabeledContent("Score", value: score["score"] == .null ? "Unscored" : score["score"].string + " / 100")
                ForEach(["status", "band", "fit", "intent", "penalty"], id: \.self) { k in
                    if !score[k].string.isEmpty { LabeledContent(LeadCriteria.label(k), value: score[k].string) }
                }
                if score["hasRisk"].enabled { Label("Reported risk", systemImage: "exclamationmark.triangle") }
                ForEach(score["factors"].entries, id: \.self) { item in
                    Section(item["label"].string) {
                        Text(item["state"].string)
                        ForEach(item["evidence"].entries, id: \.self) { entry in
                            Text(entry["quote"].string.isEmpty ? entry.string : entry["quote"].string)
                        }
                    }
                }
                if session.can("leads:edit"), !lead.archived, session.api != nil {
                    CRMAction("Refresh score", path: "/leads/" + lead.id + "/score/refresh", payload: .object([:]), keyed: false) { _ in
                        revision += 1
                    }
                }
            }
        }.navigationTitle("Lead score")
    }
}

private struct ContactManagement: View {
    let lead: RepLead
    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var rep: RepStore
    @Environment(\.dismiss) private var dismiss
    @State private var owner = ""
    @State private var reason = ""
    var body: some View {
        Form {
            if session.can("assignments:write") {
                Section("Ownership") {
                    AssigneePicker(selected: $owner)
                    CRMAction(
                        "Save assignment", path: "/leads/" + lead.id + "/assignment", method: "PATCH",
                        payload: .object([
                            "expectedVersion": .integer(lead.version), "assignedToUid": owner.isEmpty ? .null : .text(owner),
                        ]), confirms: true
                    ) { _ in finished() }
                }
            }
            if lead.needsReview && session.isAdmin {
                CRMAction(
                    "Clear contact review", path: "/leads/" + lead.id, method: "PATCH",
                    payload: .object(["expectedVersion": .integer(lead.version), "needsReview": .bool(false)]), confirms: true
                ) { _ in finished() }
            }
            Section("Do not contact") {
                Text(lead.doNotContact ? "Outreach is restricted." : "Outreach is allowed.")
                TextField("Reason", text: $reason, axis: .vertical).trackInputFocus("Focus record input")
                CRMAction(
                    lead.doNotContact ? "Allow outreach" : "Restrict outreach", path: "/leads/" + lead.id, method: "PATCH",
                    payload: .object([
                        "expectedVersion": .integer(lead.version), "doNotContact": .bool(!lead.doNotContact),
                        "suppressionReason": .text(reason),
                    ]), confirms: true
                ) { _ in finished() }.disabled(reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }.navigationTitle("Contact management").onAppear { owner = lead.assignedToUid ?? "" }
    }
    private func finished() {
        Task {
            try? await rep.loadDetail(lead.id)
            await rep.refresh()
        }
        dismiss()
    }
}

struct ActivityEditor: View {
    let event: RepActivity
    @EnvironmentObject private var rep: RepStore
    @EnvironmentObject private var session: AppSession
    @Environment(\.dismiss) private var dismiss
    @State private var notes: String
    @State private var outcome: String
    @State private var disposition: String
    @State private var due = Date.now.addingTimeInterval(3600)
    @State private var title = "Follow up"
    init(event: RepActivity) {
        self.event = event
        _notes = State(initialValue: event.notes)
        _outcome = State(initialValue: event.outcome ?? "")
        _disposition = State(initialValue: event.disposition ?? "None")
    }
    var body: some View {
        Form {
            if session.can("activities:write"), session.isAdmin || event.actorUid == session.uid {
                Section("Correct entry") {
                    TextField("Notes", text: $notes, axis: .vertical).trackInputFocus("Focus record input")
                    if event.type == "call" {
                        Picker("Outcome", selection: $outcome.trackingSelection("Outcome")) {
                            ForEach(rep.fields["outcome"] ?? [], id: \.self) { Text($0) }
                        }.withCustomInstrumentationConfig(.useControlName("Outcome"), .doNotReportStateVariable)
                        Picker("Disposition", selection: $disposition.trackingSelection("Disposition")) {
                            ForEach(rep.fields["disposition"] ?? [], id: \.self) { Text($0) }
                        }.withCustomInstrumentationConfig(.useControlName("Disposition"), .doNotReportStateVariable)
                    }
                    var data: [String: CRMValue] {
                        var d: [String: CRMValue] = [
                            "expectedRevision": .integer(event.revision ?? 1), "type": .text(event.type), "notes": .text(notes),
                        ]
                        if event.type == "call" {
                            d["outcome"] = .text(outcome)
                            d["disposition"] = .text(disposition)
                            if let duration = event.durationSeconds { d["durationSeconds"] = .integer(duration) }
                        }
                        return d
                    }
                    CRMAction("Save correction", path: "/activities/" + event.id + "/corrections", payload: .object(data)) { _ in
                        finished()
                    }
                }
            }
            if let auto = event.autoReminder, !["NoAction", "Disabled"].contains(auto["status"].string) {
                Section("Automatic follow-up") {
                    LabeledContent("Status", value: auto["status"].string)
                    Text(auto["message"].string)
                    if auto["ownerUid"].string == session.uid, session.can("tasks:write"),
                        ["Pending", "Failed", "NeedsReview", "Scheduled"].contains(auto["status"].string)
                    {
                        DatePicker("Due", selection: $due.trackingSelection("Due")).withCustomInstrumentationConfig(
                            .useControlName("Due"), .doNotReportStateVariable)
                        TextField("Task title", text: $title).trackInputFocus("Focus record input")
                        reminder("Set follow-up date", "schedule")
                        if auto["status"].string == "Failed" { reminder("Retry analysis", "retry") }
                        reminder(auto["status"].string == "Scheduled" ? "Undo scheduling" : "Dismiss suggestion", "dismiss")
                    }
                }
            }
        }.navigationTitle("Activity details")
    }
    private func reminder(_ label: StaticString, _ verb: String) -> some View {
        var body: [String: CRMValue] = ["action": .text(verb), "expectedRevision": .integer(event.revision ?? 1)]
        if verb == "schedule" {
            body["task"] = .object([
                "title": .text(title), "dueAt": .text(due.ISO8601Format()), "timezone": .text(session.preferences.timezone),
                "kind": .text("outreach"),
            ])
        }
        return CRMAction(label, path: "/activities/" + event.id + "/automatic-reminder", method: "PATCH", payload: .object(body)) { _ in
            finished()
        }
    }
    private func finished() {
        Task {
            try? await rep.loadDetail(event.leadId)
            await rep.refresh()
        }
        dismiss()
    }
}

struct TaskDetailView: View {
    let task: RepTask
    @EnvironmentObject private var rep: RepStore
    @EnvironmentObject private var session: AppSession
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var kind: String
    @State private var comment = ""
    @State private var owner = ""
    @State private var due: Date
    init(task: RepTask) {
        self.task = task
        _title = State(initialValue: task.title)
        _kind = State(initialValue: task.kind)
        _due = State(initialValue: task.dueAt)
    }
    private var own: Bool { task.canEditOwn == true || task.recipientUid == session.uid && session.uid != nil }
    var body: some View {
        Form {
            LabeledContent("Status", value: task.state)
            if let lead = task.leadId { NavigationLink("Open lead", value: AppRoute.lead(lead)) }
            if session.can("tasks:write") && (own || task.mayComplete) {
                if task.state == "Pending", own {
                    TextField("Title", text: $title).trackInputFocus("Focus record input")
                    Picker("Type", selection: $kind.trackingSelection("Type")) {
                        Text("Outreach").tag("outreach")
                        Text("Administrative").tag("administrative")
                    }.withCustomInstrumentationConfig(.useControlName("Type"), .doNotReportStateVariable)
                    change("Save task details", ["title": .text(title), "kind": .text(kind)], shared: false)
                }
                TextField("Reason for change", text: $comment, axis: .vertical).trackInputFocus("Focus record input")
                if task.state == "Pending" {
                    DatePicker("Due", selection: $due.trackingSelection("Due")).withCustomInstrumentationConfig(
                        .useControlName("Due"), .doNotReportStateVariable)
                    change(
                        "Reschedule",
                        [
                            "dueAt": .text(due.ISO8601Format()), "timezone": .text(session.preferences.timezone),
                            "comment": .text(comment),
                        ], shared: true
                    ).disabled(comment.isEmpty)
                    change(
                        "Snooze one hour",
                        [
                            "dueAt": .text(Date.now.addingTimeInterval(3600).ISO8601Format()),
                            "timezone": .text(session.preferences.timezone), "comment": .text(comment),
                        ], shared: true
                    ).disabled(comment.isEmpty)
                    if own { change("Cancel task", ["state": .text("Cancelled")], shared: false) }
                } else if task.state == "Completed" {
                    change(
                        "Reopen task",
                        [
                            "state": .text("Pending"), "dueAt": .text(due.ISO8601Format()),
                            "timezone": .text(session.preferences.timezone), "comment": .text(comment),
                        ], shared: true
                    ).disabled(comment.isEmpty)
                    DatePicker("New due date", selection: $due.trackingSelection("New due date")).withCustomInstrumentationConfig(
                        .useControlName("New due date"), .doNotReportStateVariable)
                }
                if own {
                    CRMAction(
                        "Delete task", path: "/tasks/" + task.id, method: "DELETE",
                        payload: .object(["expectedVersion": .integer(task.version)]), confirms: true
                    ) { _ in finished() }
                }
            }
            if let lead = task.leadId, task.state == "Pending", session.can("assignments:write"), session.can("leads:edit") {
                AssigneePicker(selected: $owner)
                CRMAction(
                    "Reassign task", path: "/leads/" + lead + "/tasks/" + task.id + "/assignment", method: "PATCH",
                    payload: .object(["expectedVersion": .integer(task.version), "recipientUid": .text(owner)]), confirms: true
                ) { _ in finished() }.disabled(owner.isEmpty)
            }
            Section("Change history") {
                if (task.changeHistory ?? []).isEmpty { Text(task.latestComment ?? "No changes recorded").foregroundStyle(.secondary) }
                ForEach(task.changeHistory ?? [], id: \.self) { item in
                    VStack(alignment: .leading) {
                        Text(item["action"].string)
                        Text(item["comment"].string)
                        Text(item["createdAt"].string).font(.caption)
                    }
                }
            }
        }.navigationTitle(task.title)
    }
    private func change(_ title: StaticString, _ fields: [String: CRMValue], shared: Bool) -> some View {
        let path = shared && task.canManage == true ? task.leadId.map { "/leads/" + $0 + "/tasks/" + task.id } : nil
        return CRMAction(
            title, path: path ?? "/tasks/" + task.id, method: "PATCH",
            payload: .object(fields.merging(["expectedVersion": .integer(task.version)]) { _, new in new }),
            confirms: String(describing: title) == "Cancel task"
        ) { _ in finished() }
    }
    private func finished() {
        Task { await rep.refresh() }
        dismiss()
    }
}

struct TaskDestination: View {
    let id: String
    @EnvironmentObject private var rep: RepStore
    var body: some View {
        WorkspaceLoad(load: {
            if let api = rep.api {
                let result: RepTask = try await api.request("/tasks/" + rep.segment(id))
                return result
            }
            guard let task = rep.tasks.first(where: { $0.id == id }) else { throw RepIssue.unavailable }
            return task
        }) { task in TaskDetailView(task: task) }
    }
}

struct LeadOwnerName: View {
    let lead: RepLead
    @EnvironmentObject private var session: AppSession
    @State private var owner: String?
    var body: some View {
        LabeledContent(
            "Assigned to",
            value: lead.assignedToUid == nil
                ? "Unassigned" : lead.assignedToUid == session.uid ? session.displayName : owner ?? "Workspace member"
        )
        .task(id: lead.assignedToUid) {
            owner = nil
            guard let uid = lead.assignedToUid, uid != session.uid, session.isAdmin else { return }
            if let members = try? await AssigneePicker.members(session), !Task.isCancelled {
                owner = members.first { $0["id"].string == uid }?["name"].string
            }
        }
    }
}
