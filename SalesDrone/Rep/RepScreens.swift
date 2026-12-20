import Dynatrace
import SwiftUI

struct RepRoot: View {
    let tab: AppTab
    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var store: RepStore
    var body: some View {
        Group {
            switch tab {
            case .today: TodayScreen()
            case .leads:
                DirectoryScreen(book: session.bookMode)
            case .search: SearchScreen()
            case .tasks: TasksScreen()
            default: EmptyView()
            }
        }
        .safeAreaInset(edge:.top, spacing:0) {
            if let error = store.loadError {
                VStack(alignment:.leading,spacing:4) {
                    Text(error).font(.footnote)
                    Button("Retry") {
                        MobileTelemetry.action("Retry")
                        Task { if store.isDemo { store.startDemo() } else { await store.refresh() } }
                    }.withCustomInstrumentationConfig(.useControlName("Retry"))
                }.padding().frame(maxWidth:.infinity,alignment:.leading).background(.regularMaterial)
            } else if store.loading && store.leads.isEmpty {
                ProgressView("Loading workspace").padding()
            }
        }
        .refreshable {
            MobileTelemetry.action("Refresh rep workspace")
            await store.refreshFromPull()
        }
    }
}

struct RepDestination: View {
    let route: AppRoute
    var body: some View {
        switch route {
        case .lead(let id): LeadScreen(id:id)
        case .book: DirectoryScreen(book: true)
        case .files(let id): LeadFilesScreen(id:id)
        case .journey(let id): JourneyScreen(id:id)
        case .unavailable: RepUnavailable()
        default: EmptyView()
        }
    }
}

struct RepSheet: View {
    let sheet: AppSheet
    var body: some View {
        switch sheet {
        case .logCall(let id): CallForm(id:id)
        case .reminder(let id): ReminderForm(leadID:id)
        case .newEnquiry: EnquiryForm()
        default: EmptyView()
        }
    }
}

struct RepUnavailable: View {
    @EnvironmentObject private var nav: AppNavigation
    var body: some View {
        UnavailableStateView {
            Label("Lead unavailable",systemImage:"lock")
        } description: {
            Text("You no longer have access to this lead.")
        } actions: {
            Button("Back to leads") {
                MobileTelemetry.action("Back to leads")
                nav.popToRoot(); nav.select(.leads)
            }.withCustomInstrumentationConfig(.useControlName("Back to leads"))
        }
        .navigationTitle("Lead").navigationBarTitleDisplayMode(.inline)
    }
}

struct RepMonogram: View {
    let name: String
    var size: CGFloat = 42
    var body: some View {
        Text(String(name.split(separator: " ").prefix(2).compactMap(\.first)).uppercased())
            .font(size > 45 ? .headline : .subheadline.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .padding(.horizontal, 4)
            .frame(width: size, height: size)
            .background(Color(uiColor: .tertiarySystemFill), in: Circle())
            .accessibilityHidden(true)
    }
}

private struct LeadRow: View {
    let lead: RepLead
    @EnvironmentObject private var store: RepStore
    var body: some View {
        let name = store.displayName(for: lead)
        HStack(spacing:13) {
            RepMonogram(name: name)
            VStack(alignment:.leading,spacing:4) {
                Text(name).font(.headline)
                if store.fieldConfig?.hiddenFields?.contains("company") != true && !lead.company.isEmpty {
                    Text(lead.company).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength:4)
            Text(lead.stage).font(.caption).foregroundStyle(.secondary)
        }.padding(.vertical,6)
    }
}

private struct CallSlip: View {
    let task: RepTask
    let lead: RepLead
    @EnvironmentObject private var store: RepStore
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize
    private var time: some View {
        VStack(alignment:.leading,spacing:1) {
            Text("Next call").font(.subheadline.weight(.semibold))
            Text(task.dueAt,format:.dateTime.hour().minute()).font(.largeTitle.weight(.semibold).monospacedDigit())
        }.padding(.horizontal,17).padding(.top,8)
    }
    private var artwork: some View {
        Image("PhonePlate").resizable().scaledToFit().accessibilityHidden(true)
    }
    var body: some View {
        VStack(alignment:.leading,spacing:0) {
            if typeSize.isAccessibilitySize {
                time
                artwork
            } else {
                ZStack(alignment:.topLeading) { artwork; time }
            }
            Rectangle().fill(.primary.opacity(0.36)).frame(height:0.75).padding(.horizontal,16)
            HStack {
                VStack(alignment:.leading,spacing:2) {
                    Text(store.displayName(for: lead)).font(.title2.weight(.semibold))
                    Text(lead.company).font(.subheadline)
                }
                Spacer()
                Image(systemName:"arrow.up.right").font(.title3)
            }.padding(.horizontal,17).padding(.vertical,13)
        }
        .background(scheme == .dark ? Color(red:28/255,green:28/255,blue:30/255) : Color(white:245/255))
        .clipShape(RoundedRectangle(cornerRadius:12))
    }
}

private struct TodayScreen: View {
    @EnvironmentObject private var store: RepStore
    @EnvironmentObject private var nav: AppNavigation
    private var pending: [RepTask] { store.tasks.filter { $0.state == "Pending" }.sorted { $0.dueAt < $1.dueAt } }
    private var nextCall: (RepTask, RepLead)? {
        let candidates = pending.compactMap { t -> (RepTask, RepLead)? in
            guard t.kind == "outreach", let id = t.leadId else { return nil }
            let lead = store.lead(id) ?? t.lead.map { RepLead(id:id,name:$0.name,company:$0.company ?? "") }
            guard let lead, lead.canContact else { return nil }
            return (t,lead)
        }
        return candidates.first { $0.0.dueAt >= Calendar.current.startOfDay(for:.now) } ?? candidates.first
    }

    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:0) {
                Text(Date.now,format:.dateTime.weekday(.wide).day().month(.wide))
                    .font(.subheadline).foregroundStyle(.secondary).padding(.bottom,16)
                WorkspaceDashboard(.today).padding(.bottom, 24)
                if let (task,lead) = nextCall {
                    Button {
                        MobileTelemetry.action("Open next call")
                        nav.push(.lead(lead.id))
                    } label: {
                        CallSlip(task: task, lead: lead)
                    }.withCustomInstrumentationConfig(.useControlName("Select lead directory"), .doNotReportStateVariable)
                        .buttonStyle(.plain).accessibilityIdentifier("today.nextCall").withCustomInstrumentationConfig(.useControlName("Open next call"))
                }
                HStack(alignment:.firstTextBaseline) {
                    Text("Agenda").font(.title2.bold())
                    Spacer()
                    Button("All tasks") {
                        MobileTelemetry.action("All tasks")
                        nav.select(.tasks)
                    }.font(.subheadline).withCustomInstrumentationConfig(.useControlName("All tasks"))
                }.padding(.top,20).padding(.bottom,6)
                if pending.isEmpty { Text("No upcoming tasks").foregroundStyle(.secondary).padding(.vertical,15) }
                ForEach(pending.prefix(3)) { task in
                    let overdue = task.dueAt < Calendar.current.startOfDay(for:.now)
                    Button {
                        MobileTelemetry.action("Open task")
                        if let id = task.leadId { nav.push(.lead(id)) } else { nav.select(.tasks) }
                    } label: {
                        HStack(alignment:.firstTextBaseline,spacing:12) {
                            Text(overdue ? "Overdue" : task.dueAt.formatted(date:.omitted,time:.shortened))
                                .font(.footnote.weight(.medium)).monospacedDigit()
                                .foregroundStyle(overdue ? Color.red : .secondary)
                                .frame(minWidth:65,alignment:.leading)
                            VStack(alignment:.leading,spacing:4) {
                                Text(task.title).font(.body.weight(.semibold))
                                Text(task.leadId.flatMap { store.lead($0)?.company } ?? task.lead?.company ?? (task.leadId == nil ? "Private reminder" : "Lead reminder"))
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                            Spacer()
                        }.padding(.vertical,10).contentShape(Rectangle())
                    }.buttonStyle(.plain).withCustomInstrumentationConfig(.useControlName("Open task"))
                    Divider()
                }
                Text("Recent leads").font(.title2.bold()).padding(.top,22).padding(.bottom,6)
                if store.leads.isEmpty { Text("No recent leads").foregroundStyle(.secondary).padding(.vertical,12) }
                ForEach(store.leads.prefix(7)) { lead in
                    Button {
                        MobileTelemetry.action("Open recent lead")
                        nav.push(.lead(lead.id))
                    } label: { LeadRow(lead:lead).contentShape(Rectangle()) }.buttonStyle(.plain).withCustomInstrumentationConfig(.useControlName("Open recent lead"))
                    Divider()
                }
            }.padding(.horizontal,20).padding(.bottom,16)
        }
        .navigationTitle("Today")
        .toolbar {
            ToolbarItem { Button {
                MobileTelemetry.action("Inbox")
                nav.present(.inbox)
            } label: { Label("Inbox", systemImage: "bell") }.withCustomInstrumentationConfig(.useControlName("Inbox")) }
            ToolbarItem { Button {
                MobileTelemetry.action("Account settings")
                nav.push(.settings)
                } label: {
                    AccountAvatar(size: 28)
                }.withCustomInstrumentationConfig(.useControlName("Select lead directory"), .doNotReportStateVariable)
            .accessibilityLabel("Account settings")
            .withCustomInstrumentationConfig(.useControlName("Account settings")) }
        }
    }
}

private struct DirectoryScreen: View {
    let book: Bool
    @EnvironmentObject private var store: RepStore
    @EnvironmentObject private var nav: AppNavigation
    @EnvironmentObject private var session: AppSession
    @State private var stage = ""
    @State private var criteria = LeadCriteria()
    @State private var advanced = false
    @State private var mine = false
    @State private var error: String?
    private struct Filter: Equatable {
        let stage: String
        let assignedTo: String?
        let criteria: LeadCriteria
        let leadRevision: UInt64

        var isActive: Bool { !stage.isEmpty || assignedTo != nil || criteria.active }
        var summary: String {
            [stage, assignedTo == nil ? "" : "Assigned to me", criteria.active ? "Advanced filters" : ""].filter { !$0.isEmpty }.joined(
                separator: " · ")
        }
    }
    private var filter: Filter {
        Filter(stage: stage, assignedTo: mine ? session.uid : nil, criteria: criteria, leadRevision: store.leadRevision)
    }
    private struct FilterFailure { let message: String; let cursor: String? }
    @State private var resultFilter: Filter?
    @State private var result: RepPage<RepLead>?
    @State private var requestID: UUID?
    @State private var filterError: FilterFailure?
    @State private var scores: [String: DirectoryScore] = [:]
    private var scoreRequest: DirectoryScore.Request? {
        guard session.mode == .live, session.profile?.member?.leadFeatureAccess?.intelligence == true,
            nav.tab == .leads, nav.paths[.leads]?.isEmpty != false || nav.paths[.leads]?.last == .book, let uid = session.uid else { return nil }
        return .init(uid: uid, leads: visible.map { .init(id: $0.id, version: $0.version) })
    }
    private var currentPage: RepPage<RepLead>? { resultFilter == filter ? result : nil }
    private var visible: [RepLead] { filter.isActive ? currentPage?.items ?? [] : store.leads }

    private func load(filter requested: Filter, cursor: String? = nil) async {
        guard requested == filter, !Task.isCancelled else { return }
        if resultFilter != requested {
            resultFilter = requested
            requestID = nil
            result = nil
            filterError = nil
        }
        guard requested.isActive else { return }
        if let cursor, requestID != nil || cursor != result?.nextCursor { return }
        let id = UUID()
        requestID = id
        filterError = nil
        defer { if requestID == id { requestID = nil } }
        do {
            let page = try await store.search(
                "", cursor: cursor, stage: requested.stage, assignedTo: requested.assignedTo, criteria: requested.criteria)
            guard !Task.isCancelled, requestID == id, filter == requested else { return }
            if let cursor {
                guard page.nextCursor != cursor else { throw RepIssue.badPage }
                let previous = result?.items ?? []
                var seen = Set(previous.map(\.id))
                result = .init(items: previous + page.items.filter { seen.insert($0.id).inserted }, nextCursor: page.nextCursor)
            } else {
                result = page
            }
        } catch {
            guard !Task.isCancelled, requestID == id, filter == requested, !(error is CancellationError) else { return }
            if let failure = error as? APIError, [401, 403].contains(failure.status) { result = nil }
            filterError = FilterFailure(message: error.localizedDescription, cursor: result == nil ? nil : cursor)
        }
    }

    var body: some View {
        List {
            Section {
                if book {
                    BookScreen(leads: visible, scores: scores)
                } else {
                    ForEach(visible) { lead in
                        HStack(spacing: 4) {
                            Button {
                                MobileTelemetry.action("Open lead")
                                nav.push(.lead(lead.id))
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    LeadRow(lead: lead)
                                    if let summary = scores[lead.id]?.summary(version: lead.version) {
                                        Text(summary).font(.caption).foregroundStyle(.secondary)
                                    }
                                }.contentShape(Rectangle())
                            }.withCustomInstrumentationConfig(.useControlName("Select lead directory"), .doNotReportStateVariable)
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("leads.open")
                            .withCustomInstrumentationConfig(.useControlName("Open lead"))

                            LeadCallButton(lead: lead, contacts: store.phoneContacts(for: lead),
                                           identifier: "leads.call", error: $error)
                        }
                        .contextMenu {
                            if session.can("leads:edit") {
                                Menu("Change sales stage") {
                                    ForEach(store.fields["stage"] ?? [], id: \.self) { stage in
                                        Button(stage) {
                                            MobileTelemetry.action("Select lead directory")
                                            Task {
                                                do {
                                                    try await store.loadDetail(lead.id); var updated = lead; updated.stage = stage;
                                                    try await store.editLead(lead, to: updated)
                                                } catch { self.error = error.localizedDescription }
                                            }
                                        }.withCustomInstrumentationConfig(
                                            .useControlName("Select lead directory"), .doNotReportStateVariable)
                                    }
                                }
                            }
                        }
                    }
                }
                if filter.isActive, resultFilter != filter || requestID != nil {
                    ProgressView("Filtering leads")
                } else if filter.isActive, let filterError {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(filterError.message).foregroundStyle(.secondary)
                        Button("Retry") {
                            MobileTelemetry.action("Retry lead filters")
                            Task { await load(filter: filter, cursor: filterError.cursor) }
                        }.withCustomInstrumentationConfig(.useControlName("Retry lead filters"))
                    }
                } else if filter.isActive, let next = currentPage?.nextCursor {
                    Button(visible.isEmpty ? "Continue searching" : "Load more leads") {
                        MobileTelemetry.action("Load more leads")
                        Task { await load(filter: filter, cursor: next) }
                    }.withCustomInstrumentationConfig(.useControlName("Load more leads"))
                } else if visible.isEmpty {
                    Text("No matching leads").foregroundStyle(.secondary).accessibilityIdentifier("leads.empty")
                } else if !filter.isActive && store.nextLeadPage != nil {
                    Button("Load more leads") {
                        MobileTelemetry.action("Load more leads")
                        Task { do { try await store.loadMoreLeads() } catch { self.error = error.localizedDescription } }
                    }.withCustomInstrumentationConfig(.useControlName("Load more leads"))
                }
            } header: {
                HStack {
                    Text(filter.isActive ? filter.summary : "Recently updated")
                        .accessibilityIdentifier("leads.filterSummary")
                    Spacer()
                    if !filter.isActive || currentPage != nil {
                        if !filter.isActive, let total = store.dashboard?.coverage.totalLeads, total > visible.count {
                            Text("\(visible.count) of \(total) leads")
                        } else { Text(visible.count == 1 ? "1 lead" : "\(visible.count) leads") }
                    }
                }.textCase(nil)
            }
            Section {
                if store.fieldConfig?.hiddenFields?.contains("company") != true {
                    NavigationLink("Companies", value: AppRoute.companies)
                }
                if session.can("leads:edit") {
                    NavigationLink("Batch edit leads") { BatchLeadEditor(leads: visible) }.withCustomInstrumentationConfig(
                        .useControlName("Batch edit leads"), .doNotReportStateVariable)
                }
                if !book { NavigationLink("Book mode",value:AppRoute.book) }
                if session.canExport {
                    NavigationLink("Export leads") {
                        WorkspaceReport(directory: criteria, initialStage: stage, mine: mine ? session.uid : nil)
                    }.withCustomInstrumentationConfig(.useControlName("Export leads"), .doNotReportStateVariable)
                }
            }
        }
        .listStyle(.plain).navigationTitle(book ? "Book mode" : "Leads")
        .sheet(isPresented: $advanced) { NavigationStack { LeadConditionsForm(applied: $criteria, limit: mine ? 15 : 16) } }
        .task(id:filter) { await load(filter:filter) }
        .directoryScores(scoreRequest, scores: $scores)
        .refreshable {
            MobileTelemetry.action("Refresh lead directory")
            let requested = filter
            await store.refreshFromPull()
            // A changed lead revision already starts a fresh task for the active filter.
            if filter == requested { await load(filter: requested) }
        }
        .toolbar {
            ToolbarItem {
                Menu {
                    Picker("Sales stage",selection:$stage.trackingSelection("Sales stage")) {
                        Text("All stages").tag("")
                        ForEach(store.fields["stage"] ?? [],id:\.self) { Text($0).tag($0) }
                    }.withCustomInstrumentationConfig(.useControlName("Sales stage"), .doNotReportStateVariable)
                    Toggle("Assigned to me", isOn: $mine.trackingSelection("Assigned to me")).disabled(
                        session.uid == nil || (!mine && criteria.conditions.count >= 16)
                    )
                    .withCustomInstrumentationConfig(.useControlName("Assigned to me"), .doNotReportStateVariable)
                    Button("Advanced filters") {
                        MobileTelemetry.action("Advanced filters")
                        advanced = true
                    }.withCustomInstrumentationConfig(.useControlName("Advanced filters"), .doNotReportStateVariable)
                    if filter.isActive {
                        Button("Clear filters") {
                            MobileTelemetry.action("Clear lead filters")
                            stage = ""
                            mine = false
                            criteria = .init()
                        }.accessibilityIdentifier("leads.clearFilters").withCustomInstrumentationConfig(.useControlName("Clear lead filters"))
                    }
                } label: {
                    Label("Filters", systemImage: filter.isActive ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease")
                }
                .accessibilityIdentifier("leads.filters")
                .withCustomInstrumentationConfig(.useControlName("Lead filters"))
            }
            if session.can("leads:create") {
                ToolbarItem {
                    Button {
                        MobileTelemetry.action("New enquiry")
                        nav.present(.newEnquiry)
                    } label: { Label("New enquiry", systemImage: "plus") }.accessibilityIdentifier("leads.new").withCustomInstrumentationConfig(.skipInstrumentation)
                }
            }
        }
        .repError($error)
    }
}

private struct SearchScreen: View {
    @EnvironmentObject private var nav: AppNavigation
    @EnvironmentObject private var store: RepStore
    @State private var result: [RepLead] = []
    @State private var cursor: String?
    @State private var queried = ""
    @State private var error: String?
    @State private var pending = false
    private var query: String { nav.query.trimmingCharacters(in:.whitespacesAndNewlines) }
    var body: some View {
        List {
            if query.isEmpty { QuickNavigationButton() }
            Section(query.isEmpty ? "Recently opened" : "Matching leads") {
                ForEach(query.isEmpty ? store.leads : (queried == query ? result : [])) { lead in
                    NavigationLink(value:AppRoute.lead(lead.id)) { LeadRow(lead:lead) }
                }
                if pending { ProgressView() }
                else if !query.isEmpty && queried == query && result.isEmpty { Text("No leads found").foregroundStyle(.secondary) }
                if let cursor, !query.isEmpty, query == queried, !pending {
                    Button("Load more results") {
                        MobileTelemetry.action("Load more results")
                        Task { await fetch(cursor:cursor, text:query) }
                    }.withCustomInstrumentationConfig(.useControlName("Load more results"))
                }
            }
        }.listStyle(.plain).navigationTitle("Search")
        .trackSearchActivation("Open lead search")
        .task(id:query) {
            let text = query
            cursor = nil
            if text.isEmpty { pending = false; result = []; queried = ""; return }
            pending = true
            do { try await Task.sleep(for:.milliseconds(200)) } catch { return }
            await fetch(cursor:nil,text:text)
        }
        .repError($error)
    }
    private func fetch(cursor: String?, text: String) async {
        pending = true
        defer { if query == text { pending = false } }
        do {
            let page = try await store.search(text,cursor:cursor)
            guard !Task.isCancelled, query == text else { return }
            if cursor == nil { result = page.items } else { result += page.items }
            self.cursor = page.nextCursor
            queried = text
        } catch {
            if !Task.isCancelled && !(error is CancellationError) && query == text { self.error = error.localizedDescription }
        }
    }
}

extension View {
    func repError(_ message: Binding<String?>) -> some View {
        alert("Couldn’t finish",isPresented:Binding(get:{ message.wrappedValue != nil },set:{ if !$0 { message.wrappedValue = nil } })) {
            Button("OK",role:.cancel) {
                MobileTelemetry.action("OK")
            }.withCustomInstrumentationConfig(.useControlName("OK"))
        } message: { Text(message.wrappedValue ?? "") }
    }
}

private struct TasksScreen: View {
    @EnvironmentObject private var store: RepStore
    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var nav: AppNavigation
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var state = "Pending"
    @State private var editing: RepTaskChange?
    private var groups: [(String,[RepTask])] {
        let tasks = store.tasks.filter { $0.state == state }.sorted { $0.dueAt < $1.dueAt }
        let cal = Calendar.current
        let today = cal.startOfDay(for:.now)
        let parts = Dictionary(grouping:tasks) { task in
            state == "Pending" ? max(cal.startOfDay(for:task.dueAt), today.addingTimeInterval(-1)) : cal.startOfDay(for:task.dueAt)
        }
        return parts.keys.sorted().map { date in
            let label = date < today && state == "Pending" ? "Overdue" : date.formatted(.dateTime.weekday(.wide).day().month(.wide))
            return (label,parts[date] ?? [])
        }
    }
    private var statusPicker: some View {
        Picker("Task status",selection:$state.trackingSelection("Task status")) {
            ForEach(["Pending","Completed","Cancelled"],id:\.self) { Text($0) }
        }.withCustomInstrumentationConfig(.useControlName("Task status"), .doNotReportStateVariable)
    }
    var body: some View {
        List {
            Group {
                if typeSize.isAccessibilitySize { statusPicker.pickerStyle(.menu) }
                else { statusPicker.pickerStyle(.segmented) }
            }.listRowSeparator(.hidden)
            if groups.isEmpty { UnavailableStateView("No \(state.lowercased()) tasks",systemImage:"checklist") }
            ForEach(groups,id:\.0) { group in
                let (title, tasks) = group
                Section(title) {
                    ForEach(tasks) { task in
                        HStack(alignment:.top,spacing:13) {
                            if task.mayComplete && task.state == "Pending" {
                                Button {
                                    MobileTelemetry.action("Complete task")
                                    editing = .init(task:task,reschedule:false)
                                } label: { Label("Complete \(task.title)", systemImage: "circle") }.labelStyle(.iconOnly).buttonStyle(.borderless).withCustomInstrumentationConfig(.useControlName("Complete task"))
                            } else { Image(systemName:task.state == "Completed" ? "checkmark.circle.fill" : "circle").foregroundStyle(.secondary) }
                            VStack(alignment:.leading,spacing:5) {
                                NavigationLink {
                                    TaskDetailView(task: task)
                                } label: {
                                    Text(task.title).font(.body.weight(.semibold))
                                }.withCustomInstrumentationConfig(.useControlName("Open lead directory"), .doNotReportStateVariable)
                                if let id = task.leadId {
                                    let title = store.lead(id).map { store.displayName(for: $0) } ?? task.lead?.name ?? "Open lead"
                                    Button(title) {
                                        MobileTelemetry.action("Open task lead")
                                        nav.push(.lead(id))
                                    }.withCustomInstrumentationConfig(
                                        .useControlName("Select lead directory"), .doNotReportStateVariable
                                    )
                                        .font(.subheadline).buttonStyle(.borderless).withCustomInstrumentationConfig(.useControlName("Open task lead"))
                                } else { Label("Private reminder",systemImage:"lock").font(.caption).foregroundStyle(.secondary) }
                            }
                            Spacer(minLength:4)
                            Text(task.dueAt.formatted(date:.omitted,time:.shortened)).font(.footnote).monospacedDigit()
                        }.padding(.vertical,6)
                            .swipeActions(edge:.trailing,allowsFullSwipe:false) {
                                if task.mayComplete && task.state == "Pending" {
                                    Button {
                                        MobileTelemetry.action("Reschedule")
                                        editing = .init(task:task,reschedule:true)
                                    } label: { Label("Reschedule", systemImage: "calendar") }.withCustomInstrumentationConfig(.useControlName("Reschedule"))
                                }
                            }
                    }
                }
            }
        }.listStyle(.plain).navigationTitle("Tasks")
        .toolbar {
            if session.can("tasks:write") {
                ToolbarItem { Button {
                    MobileTelemetry.action("New reminder")
                    nav.present(.reminder(nil))
                } label: { Label("New reminder", systemImage: "plus") }.withCustomInstrumentationConfig(.useControlName("New reminder")) }
            }
        }
        .sheet(item:$editing) { change in NavigationStack { TaskChangeForm(change:change) } }
    }
}
