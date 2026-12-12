import Dynatrace
import SwiftUI

private struct AssistantThread: Decodable, Identifiable {
    let id: String
    let updatedAt: String?
    var version: Int? = nil
}

private struct AssistantMessage: Decodable, Identifiable {
    struct Answer: Decodable {
        struct Source: Decodable { let leadId, name, text: String? }
        let text: String?
        let sources: [Source]?
        var parts: [CRMValue]? = nil
    }
    let id, status: String
    var version: Int? = nil
    let question: String?
    let answer: Answer?
}

struct WorkspaceAssistant: View {
    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var rep: RepStore
    @State private var thread: String?
    @State private var messages: [AssistantMessage] = []
    @State private var question = ""
    @State private var sending = false
    @State private var older: String?
    @State private var loadingOlder = false
    @State private var historyRevision = 0
    @State private var showHistory = false
    @State private var error: String?
    @State private var conversationKey = UUID()
    @State private var questionKey = UUID()
    @State private var sentDraft = ""
    @State private var active = UUID()
    @State private var pending: String?

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    if let older, let thread {
                        Button("Load earlier messages") {
                            MobileTelemetry.action("Load earlier messages")
                            Task { await loadOlder(thread, older) }
                        }.withCustomInstrumentationConfig(.useControlName("Load earlier messages"), .doNotReportStateVariable).disabled(
                            loadingOlder)
                    }
                    if messages.isEmpty {
                        if session.mode == .demo {
                            message(demoAnswer("How many of my leads are qualified?"))
                        } else {
                            UnavailableStateView("Ask about your leads", systemImage: "text.bubble", description: Text("Start a conversation or open one from History."))
                        }
                    }
                    ForEach(messages) { item in
                        message(item).id(item.id)
                    }
                    if let error { Text(error).font(.footnote).foregroundStyle(.secondary) }
                }.padding(.horizontal, 22).padding(.vertical)
            }
            .onValueChange(of: messages.last?.id) { id in if let id { proxy.scrollTo(id, anchor: .bottom) } }
        }
        .safeAreaInset(edge: .bottom) {
            HStack {
                TextField("Ask about your leads", text: $question, axis: .vertical).trackInputFocus("Focus assistant question")
                    .lineLimit(1...4).disabled(sending)
                Button {
                    MobileTelemetry.action("Send")
                    Task { await send() }
                } label: {
                    Label("Send", systemImage: "arrow.up.circle.fill")
                }.withCustomInstrumentationConfig(.useControlName("Select research"), .doNotReportStateVariable)
                    .labelStyle(.iconOnly).disabled(sending || pending != nil || question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty).withCustomInstrumentationConfig(.useControlName("Send"))
            }
            .padding(.horizontal, 16).padding(.vertical, 12).background(.thinMaterial, in: Capsule())
            .padding(.horizontal, 16).padding(.bottom, 6)
        }
        .navigationTitle("Lead Assistant")
        .toolbar {
            if session.mode == .live {
                Button {
                    MobileTelemetry.action("History")
                    showHistory = true
                } label: { Label("History", systemImage: "clock") }.disabled(sending).withCustomInstrumentationConfig(.useControlName("History"))
            }
            Button {
                MobileTelemetry.action("New conversation")
                reset()
            } label: { Label("New conversation", systemImage: "square.and.pencil") }.disabled(sending).withCustomInstrumentationConfig(.useControlName("New conversation"))
        }
        .sheet(isPresented: $showHistory) {
            NavigationStack {
                List {
                    WorkspacePages(path: "/lead-assistant/conversations", revision: historyRevision, empty: "No conversations yet.") {
                        (item: AssistantThread) in
                        Button {
                            MobileTelemetry.action("Open conversation")
                            showHistory = false
                            reset()
                            thread = item.id
                        } label: {
                            if let date = workspaceDate(item.updatedAt) { Text(date.formatted(date: .abbreviated, time: .shortened)) }
                            else { Text("Conversation") }
                        }.withCustomInstrumentationConfig(.useControlName("Open conversation"))
                        if let version = item.version {
                            CRMAction(
                                "Delete conversation", path: "/lead-assistant/conversations/" + item.id, method: "DELETE",
                                payload: .object(["expectedVersion": .integer(version)]), confirms: true
                            ) { _ in
                                if thread == item.id { reset() }; historyRevision += 1
                            }
                        }
                    }
                }.navigationTitle("History")
                .toolbar { Button("Done") {
                    MobileTelemetry.action("Done")
                    showHistory = false
                }.withCustomInstrumentationConfig(.useControlName("Done")) }
            }
        }
        .task(id: thread) {
            guard let id = thread, let api = session.api, messages.isEmpty, !sending else { return }
            do {
                let page: WorkspacePage<AssistantMessage> = try await api.request("/lead-assistant/conversations/\(id)/messages")
                try Task.checkCancellation()
                guard thread == id else { return }
                older = page.nextCursor
                messages = Array(page.items.reversed())
                pending = messages.last(where: { $0.status == "Pending" })?.id
            } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
        }
        .task(id: pending) {
            guard let id = pending, let api = session.api else { return }
            do {
                while !Task.isCancelled {
                    try await Task.sleep(for: .seconds(2))
                    let item: AssistantMessage = try await api.request("/lead-assistant/requests/\(id)")
                    try Task.checkCancellation()
                    if item.status != "Pending" {
                        if let index = messages.firstIndex(where: { $0.id == id }) { messages[index] = item }
                        pending = nil
                        return
                    }
                }
            } catch {
                if !Task.isCancelled {
                    self.error = error.localizedDescription
                    pending = nil
                }
            }
        }
        .onDisappear { active = UUID() }
    }

    private func message(_ item: AssistantMessage) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if let question = item.question {
                HStack {
                    Spacer(minLength: 32)
                    Text(question).padding(.horizontal, 14).padding(.vertical, 10)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 16))
                }
            }
            Label("Lead Assistant", systemImage: "text.bubble").font(.subheadline.weight(.semibold))
            if let answer = item.answer {
                if let text = answer.text, !text.isEmpty { Text(text).textSelection(.enabled) }
                if session.mode == .live {
                    ForEach(Array((answer.parts ?? []).enumerated()), id: \.offset) { part in
                        Text(part.element["text"].string)
                        NavigationLink("Matching leads") {
                            ResearchLeadList(
                                path: "/lead-assistant/requests/" + item.id + "/leads",
                                query: [.init(name: "part", value: String(part.offset))])
                        }.withCustomInstrumentationConfig(.useControlName("Matching leads"), .doNotReportStateVariable)
                    }
                    if answer.parts == nil {
                        NavigationLink("Matching leads") { ResearchLeadList(path: "/lead-assistant/requests/" + item.id + "/leads") }
                            .withCustomInstrumentationConfig(.useControlName("Matching leads"), .doNotReportStateVariable)
                    }
                }
                if let sources = answer.sources, !sources.isEmpty {
                    TrackedDisclosure("Toggle assistant sources", title: Text("Sources")) {
                        ForEach(Array(sources.enumerated()), id: \.offset) { entry in
                            let source = entry.element
                            if let id = source.leadId {
                                WorkspaceDirectoryLink(route: .lead(id)) { Text(source.name ?? "Open lead") }
                                    .padding(.vertical, 4)
                            } else if let text = source.text { Text(text).font(.footnote) }
                        }
                    }
                }
            } else if item.status == "Pending" {
                if let version = item.version {
                    CRMAction(
                        "Stop question", path: "/lead-assistant/requests/" + item.id + "/cancel",
                        payload: .object(["expectedVersion": .integer(version)]), keyed: false
                    ) { _ in
                        pending = nil
                        if let ix = messages.firstIndex(where: { $0.id == item.id }) {
                            messages[ix] = .init(id: item.id, status: "Cancelled", question: item.question, answer: nil)
                        }
                    }
                }
                if pending == item.id { ProgressView("Preparing answer…") }
                else { Button("Check answer") {
                    MobileTelemetry.action("Check answer")
                    pending = item.id
                }.withCustomInstrumentationConfig(.useControlName("Check answer")) }
            } else { Text(item.status).foregroundStyle(.secondary) }
        }
    }

    private func demoAnswer(_ input: String) -> AssistantMessage {
        let stage = rep.leads.map(\.stage).filter { !$0.isEmpty }.first { input.localizedCaseInsensitiveContains($0) }
        let leads = stage.map { stage in rep.leads.filter { $0.stage == stage } } ?? rep.leads
        let isCount = stage != nil || input.localizedCaseInsensitiveContains("how many") || input.localizedCaseInsensitiveContains("count")
        let text = isCount ? "\(leads.count) \(leads.count == 1 ? "lead" : "leads")\(stage.map { " in the " + $0 + " stage" } ?? " in your demo workspace")." : "The demo can count leads by sales stage. Try “How many leads are qualified?”"
        let sources = isCount ? leads.prefix(12).map { AssistantMessage.Answer.Source(leadId: $0.id, name: $0.name, text: nil) } : []
        return .init(id: UUID().uuidString, status: "Completed", question: input, answer: .init(text: text, sources: sources))
    }

    private func loadOlder(_ id: String, _ cursor: String) async {
        guard !loadingOlder, let api = session.api else { return }; loadingOlder = true; defer { loadingOlder = false }
        do {
            let page: RepPage<AssistantMessage> = try await api.request(
                "/lead-assistant/conversations/" + id + "/messages", query: [.init(name: "cursor", value: cursor)])
            guard thread == id, older == cursor, !Task.isCancelled else { return }
            guard cursor != page.nextCursor else { throw RepIssue.badPage }
            let known = Set(messages.map(\.id));
            messages.insert(contentsOf: page.items.reversed().filter { !known.contains($0.id) }, at: 0)
            older = page.nextCursor
        } catch { if thread == id { self.error = error.localizedDescription } }
    }

    private func reset() {
        older = nil
        active = UUID(); thread = nil; pending = nil; messages = []; question = ""; error = nil
        conversationKey = UUID(); questionKey = UUID(); sentDraft = ""
    }

    private func send() async {
        let asked = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !asked.isEmpty, !sending, pending == nil else { return }
        if session.mode == .demo {
            messages.append(demoAnswer(asked)); question = ""
            return
        }
        let token = active
        guard let api = session.api else { error = WorkspaceIssue.offline.localizedDescription; return }
        sending = true; error = nil
        defer { sending = false }
        do {
            if thread == nil {
                let created: AssistantThread = try await api.request("/lead-assistant/conversations", method: "POST", body: [String: String](), idempotencyKey: conversationKey)
                guard token == active else { return }
                thread = created.id
            }
            guard let thread else { return }
            if asked != sentDraft { questionKey = UUID(); sentDraft = asked }
            let item: AssistantMessage = try await api.request("/lead-assistant/conversations/\(thread)/questions", method: "POST", body: ["question": asked], idempotencyKey: questionKey)
            guard token == active else { return }
            messages.append(item); question = ""; questionKey = UUID(); sentDraft = ""
            if item.status == "Pending" { pending = item.id }
        } catch { if token == active { self.error = error.localizedDescription } }
    }
}

private struct HygieneScan: Decodable, Identifiable {
    let id, status: String
    let createdAt: String?
    let scanned, findings: Int?
    var version: Int? = nil
    var summary: CRMValue? = nil
    var summaryStatus: String? = nil
}

private struct HygieneFinding: Decodable, Identifiable {
    let id, kind: String
    let count: Int
    let issues: [String]?
    var title: String {
        switch kind {
        case "SharedContact": return "Shared contact details"
        case "IndexReview": return "Contact index review"
        default: return "Lead review"
        }
    }
}

struct WorkspaceHygiene: View {
    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var rep: RepStore
    @State private var includeArchived = false
    @State private var demoScan: Date?
    @State private var revision = 0
    @State private var busy = false
    @State private var error: String?
    @State private var scanKey = UUID()

    var body: some View {
        List {
            if session.mode == .demo {
                Section("Latest scan") {
                    LabeledContent("Leads checked", value: String(rep.leads.count))
                    if let demoScan { Text(demoScan.formatted(date: .abbreviated, time: .shortened)).font(.footnote) }
                }
                Section("Findings") {
                    let missing = rep.leads.filter { $0.phone.isEmpty || $0.needsReview }
                    TrackedDisclosure("Toggle missing lead details", title: Text("Missing details · \(missing.count)")) {
                        ForEach(missing) { lead in
                            WorkspaceDirectoryLink(route: .lead(lead.id)) { Text(lead.name) }
                        }
                    }
                    let duplicate = Dictionary(grouping: rep.leads.filter { !$0.phone.isEmpty }, by: { $0.phone.filter(\.isNumber) }).values.filter { $0.count > 1 }
                    TrackedDisclosure("Toggle duplicate lead details", title: Text("Shared phone number · \(duplicate.count)")) {
                        ForEach(duplicate.flatMap { $0 }) { lead in
                            WorkspaceDirectoryLink(route: .lead(lead.id)) { Text(lead.name) }
                        }
                    }
                }
            }
            if session.can("hygiene:run") {
                Section("Scan scope") {
                    if session.mode == .live { Toggle("Include archived leads", isOn: $includeArchived.trackingSelection("Include archived leads")).disabled(busy).withCustomInstrumentationConfig(.useControlName("Include archived leads"), .doNotReportStateVariable) }
                    Button(busy ? "Starting scan…" : "Scan leads") {
                        MobileTelemetry.action("Scan leads")
                        Task { await scan() }
                    }.disabled(busy).withCustomInstrumentationConfig(.useControlName("Scan leads"))
                }
            }
            if session.mode == .live {
                Section("Scans") {
                    WorkspacePages(path: "/lead-hygiene/scans", revision: revision, empty: "No scans yet.") { (scan: HygieneScan) in
                        NavigationLink {
                            List {
                                Section {
                                    LabeledContent("Status", value: scan.status)
                                    if let version = scan.version {
                                        if session.isAdmin {
                                            CRMAction(
                                                "Delete report", path: "/lead-hygiene/scans/" + scan.id, method: "DELETE",
                                                payload: .object(["expectedVersion": .integer(version)]), confirms: true
                                            ) { _ in revision += 1 }
                                        }
                                        if session.can("hygiene:ai"), scan.status == "Completed" {
                                            CRMAction(
                                                "Explain findings", path: "/lead-hygiene/scans/" + scan.id + "/summary",
                                                payload: .object(["expectedVersion": .integer(version)])
                                            ) { _ in revision += 1 }
                                            if let status = scan.summaryStatus { Text(status) }
                                            ForEach(scan.summary?["themes"].entries ?? [], id: \.self) { theme in
                                                Text(theme["label"].string)
                                                ForEach(theme["evidence"].entries, id: \.self) { item in
                                                    Text(item["quote"].string)
                                                }
                                            }
                                            Button("Refresh report") {
                                                MobileTelemetry.action("Refresh report")
                                                revision += 1
                                            }.withCustomInstrumentationConfig(
                                                .useControlName("Refresh report"), .doNotReportStateVariable)
                                        }
                                    }
                                    if let scanned = scan.scanned { LabeledContent("Leads checked", value: String(scanned)) }
                                }
                                if scan.status == "Completed" { Section("Findings") {
                                    WorkspacePages(path: "/lead-hygiene/scans/\(scan.id)/findings", empty: "No findings.") { (item: HygieneFinding) in
                                            NavigationLink {
                                                ResearchLeadList(
                                                    path: "/lead-hygiene/scans/" + scan.id + "/findings/" + item.id + "/leads")
                                            } label: {
                                                LabeledContent(item.title, value: String(item.count))
                                            }.withCustomInstrumentationConfig(
                                                .useControlName("Open research"), .doNotReportStateVariable)
                                        if let issues = item.issues { ForEach(issues, id: \.self) { Text($0).font(.footnote) } }
                                    }
                                } }
                            }.navigationTitle("Scan details").trackDestination("Open scan details")
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(scan.status).font(.headline)
                                if let date = workspaceDate(scan.createdAt) { Text(date.formatted()).font(.footnote).foregroundStyle(.secondary) }
                            }
                        }.withCustomInstrumentationConfig(.useControlName("Open research"), .doNotReportStateVariable)
                    }
                }
            }
            if let error { Text(error).foregroundStyle(.secondary) }
        }.navigationTitle("Lead hygiene")
        .refreshable {
            MobileTelemetry.action("Refresh lead hygiene")
            revision += 1
        }
        .onValueChange(of: includeArchived) { _ in scanKey = UUID() }
    }

    private func scan() async {
        guard !busy else { return }
        if session.mode == .demo { demoScan = .now; return }
        guard let api = session.api else { error = WorkspaceIssue.offline.localizedDescription; return }
        busy = true; error = nil
        defer { busy = false }
        do {
            let _: HygieneScan = try await api.request("/lead-hygiene/scans", method: "POST", body: ["includeArchived": includeArchived], idempotencyKey: scanKey)
            scanKey = UUID(); revision += 1
        } catch { self.error = error.localizedDescription }
    }
}

struct ResearchLeadList: View {
    let path: String
    var query: [URLQueryItem] = []
    var body: some View {
        List {
            CRMCollection(path: path, query: query, empty: "No matching leads") { lead in
                WorkspaceDirectoryLink(route: .lead(lead["id"].string.nonempty ?? lead["leadId"].string)) { Text(lead["name"].string.nonempty ?? "Open lead") }
            }
        }.navigationTitle("Matching leads")
    }
}
