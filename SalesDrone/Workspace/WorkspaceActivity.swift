import Dynatrace
import Charts
import SwiftUI

private struct InsightSnapshot: Decodable {
    struct Day: Decodable { let date: String; let calls: Int }
    struct Stage: Decodable { let label: String; let value: Int }
    struct Coverage: Decodable { let leadsTruncated: Bool; let callsTruncated: Bool }
    let trend: [Day]
    let stages: [Stage]
    let intelligenceEnabled: Bool?
    let coverage: Coverage?
}

struct WorkspaceInsights: View {
    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var rep: RepStore
    @State private var brief: String?
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        Group {
            if session.mode == .demo { view(demo) }
            else {
                WorkspaceLoad(load: {
                    guard let api = session.api else { throw WorkspaceIssue.offline }
                    let snapshot: InsightSnapshot = try await api.request("/dashboard")
                    return snapshot
                }, content: view)
            }
        }.navigationTitle("Insights")
    }

    private var demo: InsightSnapshot {
        let cal = Calendar.current
        let days = (0..<7).reversed().compactMap { cal.date(byAdding: .day, value: -$0, to: .now) }
        let stages = Dictionary(grouping: rep.leads, by: \.stage).map {
            InsightSnapshot.Stage(label: $0.key, value: $0.value.count)
        }.sorted { $0.value != $1.value ? $0.value > $1.value : $0.label < $1.label }
        return InsightSnapshot(trend: days.map { day in
            .init(date: day.formatted(.iso8601.year().month().day().dateSeparator(.dash)), calls: rep.activities.filter { $0.type.lowercased() == "call" && cal.isDate($0.createdAt, inSameDayAs: day) }.count)
        }, stages: stages, intelligenceEnabled: true, coverage: nil)
    }

    private func view(_ snapshot: InsightSnapshot) -> some View {
        let days = Array(snapshot.trend.suffix(7))
        let calls = days.reduce(0) { $0 + $1.calls }
        return ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Last 7 days").font(.subheadline).foregroundStyle(.secondary)
                HStack(alignment: .firstTextBaseline) {
                    Text(calls, format: .number).font(.largeTitle.weight(.semibold)).monospacedDigit()
                    Text("calls logged").font(.title3)
                }
                Chart(days, id: \.date) { day in
                    let label = workspaceDate(day.date + "T12:00:00Z")?.formatted(.dateTime.weekday(.abbreviated)) ?? day.date
                    BarMark(x: .value("Day", label), y: .value("Calls", day.calls), width: .ratio(0.58))
                        .foregroundStyle(day.date == days.last?.date ? Color.accentColor : Color.secondary.opacity(0.55))
                }.frame(height: 160)
                Divider().padding(.vertical, 12)
                Text("Sales stage").font(.title2.bold())
                if snapshot.stages.isEmpty { Text("No leads yet").foregroundStyle(.secondary) }
                ForEach(snapshot.stages, id: \.label) { stage in
                    HStack {
                        Text(stage.label).frame(maxWidth: .infinity, alignment: .leading)
                        ProgressView(value: Double(stage.value), total: Double(max(1, snapshot.stages.map(\.value).max() ?? 1)))
                            .frame(maxWidth: 110)
                        Text(stage.value, format: .number).monospacedDigit().frame(minWidth: 25, alignment: .trailing)
                    }.padding(.vertical, 4).accessibilityElement(children: .combine)
                }
                if snapshot.coverage?.leadsTruncated == true || snapshot.coverage?.callsTruncated == true {
                    Text("Figures cover the records scanned in this dashboard.").font(.footnote).foregroundStyle(.secondary)
                }
                if snapshot.intelligenceEnabled == true {
                    Divider().padding(.vertical, 10)
                    if let brief { Text(brief) }
                    if let error { Text(error).font(.footnote).foregroundStyle(.secondary) }
                    Button {
                        MobileTelemetry.action("Generate activity brief")
                        Task { await generate(snapshot, calls: calls) }
                    } label: { Label(busy ? "Preparing brief…" : "Get outreach brief", systemImage: "text.alignleft") }.disabled(busy).withCustomInstrumentationConfig(.useControlName("Generate activity brief"))
                }
            }.padding(.horizontal, 24).padding(.vertical, 12)
        }
    }

    private func generate(_ snapshot: InsightSnapshot, calls: Int) async {
        guard !busy else { return }
        busy = true; error = nil
        defer { busy = false }
        if session.mode == .demo {
            let pending = rep.tasks.filter { $0.state.lowercased() == "pending" }.count
            brief = "You logged \(calls) calls this week. You have \(pending) pending tasks and \(rep.leads.count) active leads."
            return
        }
        struct Brief: Decodable {
            struct Result: Decodable { let headline: String; let summary: String }
            let status: String; let brief: Result?
        }
        do {
            guard let api = session.api else { throw WorkspaceIssue.offline }
            let response: Brief = try await api.request("/dashboard/insights", method: "POST", body: [String: String]())
            if let result = response.brief { brief = result.headline + "\n" + result.summary }
            else { brief = response.status == "Processing" ? "The brief is being prepared. Check again shortly." : "An outreach brief is currently unavailable." }
        } catch { self.error = error.localizedDescription }
    }
}

private struct TeamSnapshot: Decodable {
    struct Member: Decodable, Identifiable {
        let id, name, role: String
        let assigned, calls, comments, completed: Int
    }
    let members: [Member]
    let unassigned, unlistedAssigned: Int
}

struct WorkspaceTeam: View {
    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var rep: RepStore
    @State private var range = 30

    var body: some View {
        Group {
            if session.mode == .demo {
                let cutoff = Calendar.current.date(byAdding: .day, value: -range, to: .now) ?? .distantPast
                let activities = rep.activities.filter { $0.createdAt >= cutoff }
                let member = TeamSnapshot.Member(id: "demo", name: session.displayName, role: "Demo", assigned: rep.leads.count, calls: activities.filter { $0.type.lowercased() == "call" }.count, comments: activities.filter { $0.type.lowercased() == "note" }.count, completed: rep.tasks.filter { $0.state.lowercased() == "completed" }.count)
                content(.init(members: [member], unassigned: 0, unlistedAssigned: 0))
            } else {
                WorkspaceLoad(revision: range, load: {
                    guard let api = session.api else { throw WorkspaceIssue.offline }
                    let result: TeamSnapshot = try await api.request("/team", query: [.init(name: "days", value: String(range))])
                    return result
                }, content: content)
            }
        }
        .navigationTitle("Team")
        .toolbar {
            Menu {
                Picker("Date range", selection: $range.trackingSelection("Date range")) {
                    ForEach([7, 30, 90], id: \.self) { Text("Last \($0) days").tag($0) }
                }.withCustomInstrumentationConfig(.useControlName("Date range"), .doNotReportStateVariable)
            } label: { Label("Date range", systemImage: "calendar") }.withCustomInstrumentationConfig(.useControlName("Date range"))
        }
    }

    private func content(_ team: TeamSnapshot) -> some View {
        List {
            Section("Current assignments") {
                let total = team.members.reduce(team.unlistedAssigned) { $0 + $1.assigned }
                HStack(alignment: .firstTextBaseline) {
                    Text(total, format: .number).font(.largeTitle.weight(.semibold)).monospacedDigit()
                    Text("assigned leads").foregroundStyle(.secondary)
                }
                if team.unassigned > 0 { LabeledContent("Unassigned", value: String(team.unassigned)) }
            }
            Section("Members") {
                ForEach(team.members) { member in
                    LabeledContent {
                        Text(member.assigned, format: .number).monospacedDigit()
                    } label: {
                        Text(member.name).font(.headline)
                        Text(member.role)
                    }
                }
            }
            Section("Outreach · Last \(range) days") {
                LabeledContent("Calls", value: String(team.members.reduce(0) { $0 + $1.calls }))
                LabeledContent("Comments", value: String(team.members.reduce(0) { $0 + $1.comments }))
                if session.mode != .demo {
                    LabeledContent("Tasks completed", value: String(team.members.reduce(0) { $0 + $1.completed }))
                }
            }
        }.listStyle(.plain).headerProminence(.increased)
    }
}

private struct WorkspaceNotice: Decodable, Identifiable {
    let id, title: String
    let body, leadId, readAt, createdAt: String?
}

struct InboxView: View {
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
            .init(id: task.id, title: task.title, body: task.leadId.flatMap { id in rep.leads.first { $0.id == id }?.name }, leadId: task.leadId, readAt: readDemo.split(separator: "|").contains(Substring(task.id)) ? "read" : nil, createdAt: nil)
        }
    }

    private func row(_ notice: WorkspaceNotice) -> some View {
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
        }.buttonStyle(.plain).disabled(saving)
        .accessibilityHint(notice.readAt == nil ? "Mark as read" : "Mark as unread").withCustomInstrumentationConfig(.useControlName("Open notification"))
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
