import Charts
import Dynatrace
import SwiftUI

struct DashboardSnapshot: Decodable {
    struct Bucket: Decodable {
        let label: String
        let value: Int
    }
    struct Day: Decodable {
        let date: String
        let calls, connected, newLeads: Int
    }
    struct Facts: Decodable { let overdueTasks, dueToday, pendingTasks, calls14, connected14, knownScores, highPriorityLeads: Int }
    struct Coverage: Decodable {
        let totalLeads: Int
        let leadsTruncated, callsTruncated, tasksTruncated: Bool
    }
    struct Field: Decodable { let field, label: String }
    struct Group: Decodable {
        let key, label: String
        let value: Int
        let empty, aggregate, filterable: Bool?
    }
    struct Breakdown: Decodable {
        let requested, label: String
        let field: String?
        let availableFields: [Field]
        let groups: [Group]
    }
    struct Priority: Decodable {
        let leadId, name: String
        let score: Int
    }
    let facts: Facts
    let coverage: Coverage
    let trend: [Day]
    let stages, outcomes, workload, scoreDistribution: [Bucket]
    let visualization: Breakdown
    let priority: [Priority]
    let intelligenceEnabled: Bool

    @MainActor static func demo(_ store: RepStore, grouping: String, now: Date = .now) -> Self {
        let cal = Calendar.current
        let format = DateFormatter()
        format.calendar = cal
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd"
        let days = (0..<14).reversed().compactMap { offset -> Day? in
            guard let date = cal.date(byAdding: .day, value: -offset, to: now) else { return nil }
            let calls = store.activities.filter { $0.type == "call" && cal.isDate($0.createdAt, inSameDayAs: date) }
            return Day(
                date: format.string(from: date), calls: calls.count, connected: calls.filter { $0.outcome == "Connected" }.count,
                newLeads: store.leads.filter { $0.createdAt.map { cal.isDate($0, inSameDayAs: date) } == true }.count)
        }
        func buckets(_ labels: [String]) -> [Bucket] {
            Dictionary(grouping: labels, by: { $0 }).map {
                Bucket(label: $0.key.isEmpty ? "Not recorded" : $0.key, value: $0.value.count)
            }
            .sorted { ($0.value == $1.value) ? $0.label < $1.label : $0.value > $1.value }
        }
        let pending = store.tasks.filter { $0.state == "Pending" }
        let workload = buckets(
            pending.map { task in
                if task.dueAt < now { return "Overdue" }
                if cal.isDate(task.dueAt, inSameDayAs: now) { return "Later today" }
                if cal.isDateInTomorrow(task.dueAt) { return "Tomorrow" }
                return task.dueAt < (cal.date(byAdding: .day, value: 7, to: now) ?? now) ? "Next 7 days" : "Later"
            })
        let stages = buckets(store.leads.map(\.stage))
        let group = grouping == "source" ? buckets(store.leads.map(\.source)) : stages
        let sample = Breakdown(
            requested: grouping, label: grouping == "source" ? "Source" : "Sales stage",
            field: grouping == "source" ? "source" : "stage",
            availableFields: [.init(field: "stage", label: "Sales stage"), .init(field: "source", label: "Source")],
            groups: group.map {
                .init(
                    key: $0.label, label: $0.label, value: $0.value, empty: $0.label == "Not recorded", aggregate: false,
                    filterable: true)
            })
        let facts = Facts(
            overdueTasks: pending.filter { $0.dueAt < now }.count, dueToday: workload.first { $0.label == "Later today" }?.value ?? 0,
            pendingTasks: pending.count, calls14: days.map(\.calls).reduce(0, +), connected14: days.map(\.connected).reduce(0, +),
            knownScores: 0, highPriorityLeads: 0)
        let first = cal.date(byAdding: .day, value: -13, to: cal.startOfDay(for: now)) ?? now
        return Self(
            facts: facts,
            coverage: .init(totalLeads: store.leads.count, leadsTruncated: false, callsTruncated: false, tasksTruncated: false),
            trend: days, stages: stages,
            outcomes: buckets(store.activities.filter { $0.type == "call" && $0.createdAt >= first }.map { $0.outcome ?? "" }),
            workload: workload, scoreDistribution: [], visualization: sample, priority: [], intelligenceEnabled: true)
    }
}

struct WorkspaceDashboard: View {
    let overview: Bool
    @EnvironmentObject private var rep: RepStore
    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var nav: AppNavigation
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var demoGrouping = "auto"
    @State private var error: String?
    @State private var saving = false
    private var snapshot: DashboardSnapshot? {
        rep.isDemo ? .demo(rep, grouping: demoGrouping) : rep.dashboard
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let snapshot {
                if overview {
                    Text("Workspace overview").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                }
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), alignment: .leading), count: typeSize.isAccessibilitySize ? 1 : 2),
                    spacing: 12
                ) {
                    metric("Active leads", value: snapshot.coverage.totalLeads, foot: "In your scope")
                    metric("New leads", value: snapshot.trend.map(\.newLeads).reduce(0, +), foot: "Last 14 days")
                    metric("Calls logged", value: snapshot.facts.calls14, foot: "Last 14 days")
                    metric(
                        "Connected", value: snapshot.facts.connected14,
                        foot: snapshot.facts.calls14 > 0
                            ? "\(Int((Double(snapshot.facts.connected14) / Double(snapshot.facts.calls14) * 100).rounded()))% of calls"
                            : "Of those calls")
                    metric("Open tasks", value: snapshot.facts.pendingTasks, foot: "In your scope")
                    metric("Overdue", value: snapshot.facts.overdueTasks, foot: "Open tasks past due")
                }
                if !snapshot.trend.isEmpty {
                    Text("Activity · last 14 days").font(.headline).accessibilityAddTraits(.isHeader)
                    Chart(snapshot.trend, id: \.date) { day in
                        if snapshot.trend.count == 1 {
                            PointMark(x: .value("Date", day.date), y: .value("Count", day.calls))
                                .foregroundStyle(by: .value("Series", "Calls"))
                            PointMark(x: .value("Date", day.date), y: .value("Count", day.newLeads))
                                .foregroundStyle(by: .value("Series", "New leads"))
                        }
                        LineMark(x: .value("Date", day.date), y: .value("Count", day.calls))
                            .foregroundStyle(by: .value("Series", "Calls"))
                        LineMark(x: .value("Date", day.date), y: .value("Count", day.newLeads))
                            .foregroundStyle(by: .value("Series", "New leads"))
                    }
                    .chartForegroundStyleScale(["Calls": Color.accentColor, "New leads": Color.secondary])
                    .chartXAxis(.hidden)
                    .frame(height: 115)
                }
                if overview {
                    NavigationLink("View workspace insights", value: AppRoute.insights)
                        .accessibilityIdentifier("dashboard.details")
                } else {
                    breakdown(snapshot)
                    bars("Pipeline", snapshot.stages)
                    bars("Task workload", snapshot.workload)
                    bars("Call outcomes", snapshot.outcomes)
                    if snapshot.intelligenceEnabled {
                        bars("Lead qualification", snapshot.scoreDistribution)
                        if !snapshot.priority.isEmpty {
                            Text("Priority leads").font(.title3.bold())
                            ForEach(snapshot.priority, id: \.leadId) { lead in
                                NavigationLink(value: AppRoute.lead(lead.leadId)) {
                                    LabeledContent(lead.name, value: String(lead.score))
                                }
                            }
                        }
                    }
                }
                if snapshot.coverage.leadsTruncated || snapshot.coverage.callsTruncated || snapshot.coverage.tasksTruncated {
                    Text("Breakdowns cover the records scanned. Active leads shows the total in your scope.").font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            if let message = error ?? rep.dashboardError {
                Text(message).font(.footnote).foregroundStyle(.secondary)
                Button("Retry dashboard") {
                    MobileTelemetry.action("Retry dashboard")
                    Task {
                        error = nil
                        await rep.refreshFromPull()
                    }
                }.withCustomInstrumentationConfig(.useControlName("Retry dashboard"), .doNotReportStateVariable)
            } else if snapshot == nil {
                ProgressView("Loading workspace metrics")
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func metric(_ title: String, value: Int, foot: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.subheadline.weight(.medium))
            Text(value, format: .number).font(.largeTitle.weight(.semibold)).monospacedDigit()
            Text(foot).font(.caption).foregroundStyle(.secondary)
        }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 13))
            .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(Color.secondary.opacity(0.15)))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(title))
            .accessibilityValue(Text("\(value.formatted()), \(foot)"))
            .accessibilityIdentifier("dashboard.metric." + title)
    }

    @ViewBuilder private func breakdown(_ data: DashboardSnapshot) -> some View {
        let group = data.visualization
        Text("Lead breakdown").font(.title3.bold())
        Picker(
            "Group by",
            selection: Binding(
                get: { group.requested },
                set: { value in
                    MobileTelemetry.action("Change dashboard grouping")
                    if rep.isDemo {
                        demoGrouping = value
                        return
                    }
                    Task {
                        guard let api = session.api, !saving else { return }
                        saving = true
                        defer { saving = false }
                        do {
                            let _: APIEmpty = try await api.request("/me", method: "PATCH", body: ["dashboardField": value])
                            await rep.refreshFromPull()
                            error = nil
                        } catch { self.error = error.localizedDescription }
                    }
                }
            ).trackingSelection("Group by")
        ) {
            Text("Automatic").tag("auto")
            ForEach(group.availableFields, id: \.field) { Text($0.label).tag($0.field) }
        }.disabled(saving).withCustomInstrumentationConfig(.useControlName("Group dashboard"), .doNotReportStateVariable)
        ForEach(group.groups, id: \.key) { bucket in
            if let field = group.field, bucket.aggregate != true, bucket.filterable != false {
                NavigationLink(
                    value: AppRoute.filteredLeads(field: field, value: bucket.empty == true ? "" : bucket.label, title: bucket.label)
                ) { LabeledContent(bucket.label, value: String(bucket.value)) }
            } else {
                LabeledContent(bucket.label, value: String(bucket.value))
            }
        }
    }

    @ViewBuilder private func bars(_ title: String, _ rows: [DashboardSnapshot.Bucket]) -> some View {
        if !rows.isEmpty {
            Divider()
            Text(title).font(.title3.bold()).accessibilityAddTraits(.isHeader)
            ForEach(rows, id: \.label) { row in
                HStack {
                    Text(row.label).frame(maxWidth: .infinity, alignment: .leading)
                    ProgressView(value: Double(row.value), total: Double(max(rows.map(\.value).max() ?? 0, 1))).frame(maxWidth: 85)
                    Text(row.value, format: .number).monospacedDigit()
                }.accessibilityElement(children: .combine)
            }
        }
    }
}
