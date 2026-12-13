import Dynatrace
import SwiftUI

struct DashboardSnapshot: Decodable, Equatable {
    struct Bucket: Decodable, Equatable {
        let label: String
        let value: Int
    }
    struct Day: Decodable, Equatable {
        let date: String
        let calls, connected, newLeads: Int
    }
    struct Facts: Decodable, Equatable { let overdueTasks, dueToday, pendingTasks, calls14, connected14, knownScores, highPriorityLeads: Int }
    struct Coverage: Decodable, Equatable {
        let totalLeads: Int
        let leadsTruncated, callsTruncated, tasksTruncated: Bool
    }
    struct Field: Decodable, Equatable { let field, label: String }
    struct Group: Decodable, Equatable {
        let key, label: String
        let value: Int
        let empty, aggregate, filterable: Bool?
    }
    struct Breakdown: Decodable, Equatable {
        let requested, label: String
        let field: String?
        let availableFields: [Field]
        let groups: [Group]
    }
    struct Priority: Decodable, Equatable {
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
    enum Screen { case today, workspace, insights }
    private let screen: Screen

    init(_ screen: Screen) { self.screen = screen }

    @EnvironmentObject private var rep: RepStore
    @EnvironmentObject private var session: AppSession
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var demoGrouping = "auto"
    @State private var error: String?
    @State private var saving = false
    private var snapshot: DashboardSnapshot? {
        rep.isDemo ? .demo(rep, grouping: demoGrouping) : rep.dashboard
    }

    var body: some View {
        let snapshot = self.snapshot
        VStack(alignment: .leading, spacing: 16) {
            if let snapshot {
                switch screen {
                case .today:
                    today(snapshot)
                case .workspace:
                    WorkspaceTrend(days: snapshot.trend)
                case .insights:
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
                if let notice = coverageNotice(snapshot.coverage) {
                    Text(notice).font(.footnote).foregroundStyle(.secondary)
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
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task { await rep.revisitDashboard() }
    }

    private func coverageNotice(_ coverage: DashboardSnapshot.Coverage) -> String? {
        guard coverage.leadsTruncated || coverage.callsTruncated || coverage.tasksTruncated else { return nil }
        switch screen {
        case .today: return "The active lead count covers your full scope. Other counts may be partial."
        case .workspace:
            return coverage.leadsTruncated || coverage.callsTruncated ? "Activity includes only the records scanned." : nil
        case .insights: return "Breakdowns include only the records scanned."
        }
    }

    @ViewBuilder private func today(_ snapshot: DashboardSnapshot) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                overviewTitle.fixedSize()
                Spacer()
                insightsLink.fixedSize()
            }
            VStack(alignment: .leading) {
                overviewTitle
                insightsLink
            }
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
            metric("Open tasks", value: snapshot.facts.pendingTasks, foot: "\(snapshot.facts.dueToday.formatted()) due today")
            metric("Overdue", value: snapshot.facts.overdueTasks, foot: "Open tasks past due")
        }
    }

    private var overviewTitle: some View {
        Text("Workspace overview").font(.title2.bold()).accessibilityAddTraits(.isHeader)
    }

    private var insightsLink: some View {
        NavigationLink("Insights", value: AppRoute.insights)
            .font(.subheadline.weight(.medium))
            .frame(minHeight: 44)
            .accessibilityLabel("View workspace insights")
            .accessibilityIdentifier("dashboard.details")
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
