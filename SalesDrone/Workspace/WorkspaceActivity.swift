import Dynatrace
import Charts
import SwiftUI

struct WorkspaceInsights: View {
    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var rep: RepStore
    @State private var insights: [CRMValue] = []
    @State private var brief: String?
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                WorkspaceDashboard(.insights)
                if rep.isDemo || rep.dashboard?.intelligenceEnabled == true {
                    if let brief { Text(brief) }
                    ForEach(insights, id: \.self) { insight in
                        Text(insight["title"].string).font(.headline)
                        Text(insight["detail"].string)
                        ForEach(insight["leadIds"].entries, id: \.self) { lead in
                            NavigationLink("Open lead", value: AppRoute.lead(lead.string))
                        }
                        ForEach(insight["taskIds"].entries, id: \.self) { task in
                            NavigationLink("Open reminder", value: AppRoute.task(task.string))
                        }
                    }
                    if let error { Text(error).foregroundStyle(.secondary) }
                    Button {
                        MobileTelemetry.action("Generate activity brief")
                        Task { await generate() }
                    } label: {
                        Label(busy ? "Preparing brief…" : "Get outreach brief", systemImage: "text.alignleft")
                    }.withCustomInstrumentationConfig(.useControlName("Select workspace activity"), .doNotReportStateVariable)
                        .disabled(busy).withCustomInstrumentationConfig(.useControlName("Generate activity brief"))
                }
            }.padding()
        }.navigationTitle("Insights")
            .refreshable {
                MobileTelemetry.action("Refresh metrics"); await rep.refreshFromPull()
            }
    }

    private func generate() async {
        guard !busy else { return }
        busy = true; error = nil
        defer { busy = false }
        if session.mode == .demo {
            let calls = DashboardSnapshot.demo(rep, grouping: "auto").facts.calls14
            let pending = rep.tasks.filter { $0.state.lowercased() == "pending" }.count
            brief =
                "You logged \(calls) calls in the last 14 days. You have \(pending) pending tasks and \(rep.leads.count) active leads."
            return
        }
        struct Brief: Decodable {
            struct Result: Decodable { let headline: String; let summary: String; let insights: [CRMValue]? }
            let status: String; let brief: Result?
        }
        do {
            guard let api = session.api else { throw WorkspaceIssue.offline }
            let response: Brief = try await api.request("/dashboard/insights", method: "POST", body: [String: String]())
            if let result = response.brief {
                insights = result.insights ?? []; brief = result.headline + "\n" + result.summary
            }
            else { brief = response.status == "Processing" ? "The brief is being prepared. Check again shortly." : "An outreach brief is currently unavailable." }
        } catch { self.error = error.localizedDescription }
    }
}

private struct TeamSnapshot: Decodable {
    struct Member: Decodable, Identifiable {
        let id, name, role: String
        let assigned, calls, comments, completed: Int
        var connected: Int? = nil
        var leadsWorked: Int? = nil
        var stageChanges: Int? = nil
        var pending: Int? = nil
        var overdue: Int? = nil
        var active: Bool? = nil
        var lastActivityAt: String? = nil
        var stages: [DashboardSnapshot.Bucket]? = nil
    }
    struct Day: Decodable { let date: String; let calls, comments: Int }
    var trend: [Day]? = nil
    let members: [Member]
    let unassigned, unlistedAssigned: Int
}

struct WorkspaceTeam: View {
    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var rep: RepStore
    @State private var range = 30
    @State private var start = Date.now.addingTimeInterval(-86400 * 7)
    @State private var end = Date.now
    @State private var anchor = Date.now
    private var params: [URLQueryItem] {
        if range > 1 { return [.init(name: "days", value: String(range))] }
        let finish = range == 1 ? anchor : end
        let begin = range == 1 ? finish.addingTimeInterval(-86400) : start
        let utc = ISO8601DateFormatter()
        utc.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return [.init(name: "from", value: utc.string(from: begin)), .init(name: "to", value: utc.string(from: finish))]
    }

    var body: some View {
        Group {
            if session.mode == .demo {
                let cutoff = Calendar.current.date(byAdding: .day, value: -range, to: .now) ?? .distantPast
                let activities = rep.activities.filter { $0.createdAt >= cutoff }
                let member = TeamSnapshot.Member(id: "demo", name: session.displayName, role: "Demo", assigned: rep.leads.count, calls: activities.filter { $0.type.lowercased() == "call" }.count, comments: activities.filter { $0.type.lowercased() == "note" }.count, completed: rep.tasks.filter { $0.state.lowercased() == "completed" }.count)
                content(.init(members: [member], unassigned: 0, unlistedAssigned: 0))
            } else {
                WorkspaceLoad(
                    revision: params.hashValue,
                    load: {
                    guard let api = session.api else { throw WorkspaceIssue.offline }
                        let result: TeamSnapshot = try await api.request("/team", query: params)
                    return result
                }, content: content)
            }
        }
        .navigationTitle("Team")
        .toolbar {
            Menu {
                Picker("Date range", selection: $range.trackingSelection("Date range")) {
                    Text("Last 24 hours").tag(1)
                    Text("Custom dates").tag(0)
                    ForEach([7, 30, 90], id: \.self) { Text("Last \($0) days").tag($0) }
                }.withCustomInstrumentationConfig(.useControlName("Date range"), .doNotReportStateVariable)
            } label: { Label("Date range", systemImage: "calendar") }.withCustomInstrumentationConfig(.useControlName("Date range"))
        }
    }

    private func content(_ team: TeamSnapshot) -> some View {
        List {
            if range == 0 {
                Section("Date range") {
                    DatePicker("From", selection: $start.trackingSelection("From"), in: end.addingTimeInterval(-90 * 86400)...end)
                        .withCustomInstrumentationConfig(.useControlName("From"), .doNotReportStateVariable)
                    DatePicker(
                        "Through", selection: $end.trackingSelection("Through"), in: start...start.addingTimeInterval(90 * 86400)
                    ).withCustomInstrumentationConfig(.useControlName("Through"), .doNotReportStateVariable)
                }
            }
            Section("Current assignments") {
                let total = team.members.reduce(team.unlistedAssigned) { $0 + $1.assigned }
                HStack(alignment: .firstTextBaseline) {
                    Text(total, format: .number).font(.largeTitle.weight(.semibold)).monospacedDigit()
                    Text("assigned leads").foregroundStyle(.secondary)
                }
                if team.unassigned > 0 { LabeledContent("Unassigned", value: String(team.unassigned)) }
                if team.unlistedAssigned > 0 { LabeledContent("Other owners", value: String(team.unlistedAssigned)) }
            }
            Section("Members") {
                ForEach(team.members) { member in
                    NavigationLink {
                        List {
                            memberSummary(member)
                            WorkspaceDirectoryLink(route: .filteredLeads(field: "assignedToUid", value: member.id, title: "Assigned leads")) { Text("Assigned leads") }
                            CRMCollection(
                                path: "/team/members/" + member.id + "/activities", query: params, empty: "No activity in this period"
                            ) { activity in
                                WorkspaceDirectoryLink(route: .lead(activity["lead"]["id"].string)) {
                                    VStack(alignment: .leading) {
                                        Text(activity["lead"]["name"].string);
                                        Text(activity["notes"].string.nonempty ?? activity["outcome"].string).font(.subheadline)
                                    }
                                }
                            }
                        }.navigationTitle(member.name)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            LabeledContent(member.name, value: String(member.assigned))
                            if let worked = member.leadsWorked {
                                Text("\(worked) worked · \(member.calls) calls · \(member.comments) comments")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }.withCustomInstrumentationConfig(.useControlName("Open workspace activity"), .doNotReportStateVariable)
                }
            }
            Section(
                range == 0 ? "Outreach · selected dates" : range == 1 ? "Outreach · last 24 hours" : "Outreach · Last \(range) days"
            ) {
                LabeledContent("Calls", value: String(team.members.reduce(0) { $0 + $1.calls }))
                LabeledContent("Comments", value: String(team.members.reduce(0) { $0 + $1.comments }))
                if session.mode != .demo {
                    LabeledContent("Tasks completed", value: String(team.members.reduce(0) { $0 + $1.completed }))
                    LabeledContent("Connected", value: String(team.members.compactMap(\.connected).reduce(0, +)))
                    LabeledContent("Stage changes", value: String(team.members.compactMap(\.stageChanges).reduce(0, +)))
                }
            }
            if let trend = team.trend, !trend.isEmpty {
                TrackedDisclosure("Review daily team activity", title: Text("Daily activity (UTC)")) {
                    ForEach(trend, id: \.date) { day in
                        LabeledContent(day.date, value: "\(day.calls) calls · \(day.comments) comments")
                    }
                }
            }
        }.listStyle(.plain).headerProminence(.increased)
    }

    @ViewBuilder private func memberSummary(_ person: TeamSnapshot.Member) -> some View {
        Section("Outreach") {
            LabeledContent("Role", value: person.role)
            if person.active == false { Text("Inactive member") }
            if let worked = person.leadsWorked { LabeledContent("Leads worked", value: String(worked)) }
            LabeledContent("Calls", value: String(person.calls))
            if let connected = person.connected { LabeledContent("Connected", value: String(connected)) }
            LabeledContent("Comments", value: String(person.comments))
            if let changes = person.stageChanges { LabeledContent("Stage changes", value: String(changes)) }
            if let last = workspaceDate(person.lastActivityAt) { LabeledContent("Last activity", value: last.formatted()) }
        }
        Section("Tasks") {
            if let pending = person.pending { LabeledContent("Pending", value: String(pending)) }
            if let overdue = person.overdue { LabeledContent("Overdue", value: String(overdue)) }
            LabeledContent("Completed", value: String(person.completed))
        }
        if let stages = person.stages, !stages.isEmpty {
            Section("Current assigned lead stages") {
                ForEach(stages, id: \.label) { stage in LabeledContent(stage.label, value: String(stage.value)) }
            }
        }
    }
}

private struct WorkspaceNotice: Decodable, Identifiable {
    let id, title: String
    let body, leadId, readAt, createdAt: String?
    var taskId: String? = nil
}

struct InboxView: View {
    @EnvironmentObject private var nav: AppNavigation
    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var rep: RepStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage("salesdrone.demo.inbox.read") private var readDemo = ""
    @State private var revision = 0
    @State private var saving = false
    @State private var error: String?

    var body: some View {
        List {
            if session.mode == .demo {
                let notices = demo
                if notices.isEmpty { Text("You’re all caught up.").foregroundStyle(.secondary) }
                ForEach(notices) { notice in
                    row(notice)
                }
            } else {
                WorkspacePages(path: "/notifications", revision: revision, empty: "You’re all caught up.") { (notice: WorkspaceNotice) in row(notice) }
            }
            if let error { Text(error).foregroundStyle(.secondary) }
        }.listStyle(.plain).navigationTitle("Inbox")
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") {
            MobileTelemetry.action("Done")
            dismiss()
        }.withCustomInstrumentationConfig(.useControlName("Done")) } }
    }

    private var demo: [WorkspaceNotice] {
        rep.tasks.filter { $0.state.lowercased() == "pending" }.prefix(4).map { task in
            .init(
                id: task.id, title: task.title, body: task.leadId.flatMap { id in rep.leads.first { $0.id == id }?.name },
                leadId: task.leadId, readAt: readDemo.split(separator: "|").contains(Substring(task.id)) ? "read" : nil, createdAt: nil,
                taskId: task.id)
        }
    }

    @ViewBuilder private func row(_ notice: WorkspaceNotice) -> some View {
        Button {
            MobileTelemetry.action("Open notification")
            Task { await mark(notice) }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Circle().fill(notice.readAt == nil ? Color.accentColor : .clear).frame(width: 8, height: 8)
                VStack(alignment: .leading, spacing: 5) {
                    Text(notice.title).font(.headline)
                    if let detail = notice.body { Text(detail).font(.subheadline).foregroundStyle(.secondary) }
                }
                Spacer()
                if let date = workspaceDate(notice.createdAt) {
                    Text(date, format: .dateTime.month().day()).font(.caption).foregroundStyle(.secondary)
                }
            }.padding(.vertical, 6)
        }.withCustomInstrumentationConfig(.useControlName("Select workspace activity"), .doNotReportStateVariable).buttonStyle(.plain)
            .disabled(saving)
        .accessibilityHint(notice.readAt == nil ? "Mark as read" : "Mark as unread").withCustomInstrumentationConfig(.useControlName("Open notification"))
        if let id = notice.taskId {
            Button("Open task") {
                MobileTelemetry.action("Open task")
                dismiss(); nav.select(.tasks); nav.push(.task(id))
            }.withCustomInstrumentationConfig(.useControlName("Open task"), .doNotReportStateVariable)
        } else if let id = notice.leadId {
            Button("Open lead") {
                MobileTelemetry.action("Open lead")
                dismiss(); nav.select(.leads); nav.push(.lead(id))
            }.withCustomInstrumentationConfig(.useControlName("Open lead"), .doNotReportStateVariable)
        }
    }

    private func mark(_ notice: WorkspaceNotice) async {
        guard !saving else { return }
        if session.mode == .demo {
            var ids = Set(readDemo.split(separator: "|").map(String.init))
            if ids.contains(notice.id) { ids.remove(notice.id) } else { ids.insert(notice.id) }
            readDemo = ids.sorted().joined(separator: "|")
            return
        }
        saving = true; error = nil
        defer { saving = false }
        do {
            guard let api = session.api else { throw WorkspaceIssue.offline }
            let _: APIEmpty = try await api.request("/notifications/\(notice.id)", method: "PATCH", body: ["read": notice.readAt == nil])
            revision += 1
        } catch { self.error = error.localizedDescription }
    }
}
