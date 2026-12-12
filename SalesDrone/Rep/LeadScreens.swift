import Dynatrace
import SwiftUI
import QuickLook
import UniformTypeIdentifiers

private struct LeadHeader: View {
    let lead: RepLead
    @EnvironmentObject private var store: RepStore
    var body: some View {
        let name = store.displayName(for: lead)
        HStack(spacing:12) {
            RepMonogram(name: name, size:54)
            VStack(alignment:.leading,spacing:2) {
                Text(name).font(.title.weight(.semibold))
                if let header = store.fieldConfig?.headerFields, !header.isEmpty {
                    ForEach(header.filter { $0 != "name" && store.fieldConfig?.hiddenFields?.contains($0) != true }, id: \.self) {
                        key in
                        let value = LeadCriteria.values(lead, key).joined(separator: ", ")
                        if !value.isEmpty { Text(value).font(.subheadline).foregroundStyle(.secondary) }
                    }
                } else if store.fieldConfig?.hiddenFields?.contains("company") != true {
                    Text(lead.company).font(.subheadline).foregroundStyle(.secondary)
                }
            }
        }
    }
}

enum LeadHistoryItem: Identifiable {
    case activity(RepActivity), task(RepTask)

    var id: String {
        switch self {
        case .activity(let event): "activity-" + event.id
        case .task(let task): "task-" + task.id
        }
    }
    var recordedAt: Date? {
        switch self {
        case .activity(let event): event.imported == true ? nil : event.createdAt
        case .task(let task): task.createdAt
        }
    }
}

struct LeadScreen: View {
    let id: String
    @EnvironmentObject private var store: RepStore
    @EnvironmentObject private var nav: AppNavigation
    @EnvironmentObject private var session: AppSession
    @Environment(\.scenePhase) private var phase
    @State private var loaded: String?
    @State private var error: String?
    @State private var unavailable = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var activity = "All"
    @State private var linkedTasks: [RepTask] = []
    @State private var taskHistoryError: String?
    @State private var commenting = false
    @State private var editing: RepLead?
    @State private var archiveCandidate: RepLead?
    @State private var confirmingArchive = false
    @State private var archiving = false
    @State private var actionError: String?
    private let segments = ["All","Comments","Calls","More"]
    private var events: [RepActivity] {
        store.activities.filter {
            $0.leadId == id && (activity == "All" || $0.type == ["Comments":"note","Calls":"call","More":"change"][activity])
        }.sorted { ($0.imported == true ? Date.distantPast : $0.createdAt) > ($1.imported == true ? Date.distantPast : $1.createdAt) }
    }

    private var history: [LeadHistoryItem] {
        let entries =
            events.map(LeadHistoryItem.activity)
            + (activity == "All" ? linkedTasks.map(LeadHistoryItem.task) : [])
        return entries.sorted { ($0.recordedAt ?? .distantPast) > ($1.recordedAt ?? .distantPast) }
    }

    private var activityPicker: some View {
        Picker("Activity",selection:$activity.trackingSelection("Activity")) {
            ForEach(segments,id:\.self) { Text($0) }
        }.withCustomInstrumentationConfig(.useControlName("Activity"), .doNotReportStateVariable)
    }
    var body: some View {
        Group {
            if unavailable { RepUnavailable() }
            else if let lead = store.lead(id), store.isDemo || loaded == id {
                ScrollView {
                    VStack(alignment:.leading,spacing:0) {
                        LeadHeader(lead:lead).padding(.bottom,21)
                        Divider()
                        ForEach(store.phoneContacts(for: lead)) { contact in
                            HStack(spacing: 4) {
                                LabeledContent(contact.label) {
                                    if contact.value.isEmpty {
                                        Text("Not provided").foregroundStyle(.secondary)
                                    } else {
                                        Text(verbatim: contact.value)
                                            .accessibilityIdentifier(contact.id == "phone" ? "lead.phone" : "lead.phone.additional")
                                    }
                                }
                                LeadCallButton(lead: lead, contacts: [contact], identifier: "lead.call", error: $actionError)
                            }
                            .frame(minHeight: 44)
                            Divider()
                        }
                        LabeledContent("Sales stage",value:lead.stage).padding(.vertical,12)
                        Divider()
                        LeadOwnerName(lead: lead).padding(.vertical, 12)
                        Divider()
                        if !lead.canContact {
                            Label(lead.doNotContact ? "Do not contact" : "Contact details need review",systemImage:"exclamationmark.circle").font(.subheadline).padding(.top,12)
                        }
                        LeadAttributes(lead: lead).padding(.vertical, 12)
                        Text("Conversation").font(.title2.bold()).padding(.top,24).padding(.bottom,11)
                        if typeSize.isAccessibilitySize { activityPicker.pickerStyle(.menu) }
                        else { activityPicker.pickerStyle(.segmented) }
                        if history.isEmpty { Text("No activity in this view").foregroundStyle(.secondary).padding(.vertical, 22) }
                        ForEach(history) { item in
                            switch item {
                            case .activity(let event):
                            VStack(alignment:.leading,spacing:8) {
                                    Text(
                                        event.imported == true
                                            ? "Original date not recorded"
                                            : event.createdAt.formatted(date: .abbreviated, time: .shortened)
                                    ).font(.footnote).foregroundStyle(.secondary)
                                if let outcome = event.outcome {
                                    Text([outcome,event.disposition].compactMap { $0 }.filter { $0 != "None" }.joined(separator:" · ")).font(.headline)
                                }
                                if !event.notes.isEmpty { Text(event.notes).font(.body) }
                                    if event.autoReminder != nil
                                        || (["call", "note"].contains(event.type) && session.can("activities:write")
                                            && (session.isAdmin || event.actorUid == session.uid))
                                    {
                                        NavigationLink("Review activity") { ActivityEditor(event: event) }
                                            .withCustomInstrumentationConfig(
                                                .useControlName("Review activity"), .doNotReportStateVariable)
                                    }
                                if event.actorUid != nil, event.actorUid == session.uid {
                                    Text(session.displayName).font(.footnote.weight(.semibold))
                                }
                            }.frame(maxWidth:.infinity,alignment:.leading).padding(.vertical,15)
                            case .task(let task):
                                NavigationLink {
                                    TaskDetailView(task: task)
                                } label: {
                                    VStack(alignment: .leading) {
                                        Text(
                                            task.createdAt?.formatted(date: .abbreviated, time: .shortened)
                                                ?? "Created date not recorded"
                                        ).font(.footnote).foregroundStyle(.secondary)
                                        LabeledContent(task.title, value: task.state)
                                    }
                                }.padding(.vertical, 8).withCustomInstrumentationConfig(
                                    .useControlName("Open linked task"), .doNotReportStateVariable)
                            }
                            Divider()
                        }
                        if activity == "All", let taskHistoryError { Text(taskHistoryError).foregroundStyle(.secondary) }
                        if session.can("activities:write") {
                            Button {
                                MobileTelemetry.action("Add comment")
                                commenting = true
                            } label: { Label("Add comment", systemImage: "square.and.pencil") }.padding(.vertical,16).withCustomInstrumentationConfig(.useControlName("Add comment"))
                        }
                        Divider()
                        NavigationLink("Files",value:AppRoute.files(id)).padding(.vertical,12)
                        Divider()
                        NavigationLink("Lead journey",value:AppRoute.journey(id)).padding(.vertical,12)
                    }.padding(.horizontal,20).padding(.vertical,12)
                }
                .refreshable {
                    MobileTelemetry.action("Refresh lead details")
                    await reload()
                }
                .toolbar {
                    ToolbarItem {
                        Menu {
                            if session.can("leads:edit"), !lead.archived {
                                Button {
                                    MobileTelemetry.action("Edit lead")
                                    editing = lead
                                } label: { Label("Edit lead", systemImage: "pencil") }.withCustomInstrumentationConfig(.useControlName("Edit lead"))
                                Divider()
                            }
                            Button {
                                MobileTelemetry.action("Files")
                                nav.push(.files(id))
                            } label: { Label("Files", systemImage: "doc") }.withCustomInstrumentationConfig(.useControlName("Files"))
                            Button {
                                MobileTelemetry.action("Lead journey")
                                nav.push(.journey(id))
                            } label: { Label("Lead journey", systemImage: "list.bullet") }.withCustomInstrumentationConfig(.useControlName("Lead journey"))
                            if session.can("leads:edit"), !lead.archived {
                                Divider()
                                Button(role: .destructive) {
                                    MobileTelemetry.action("Archive lead")
                                    archiveCandidate = lead
                                    confirmingArchive = true
                                } label: { Label("Archive lead", systemImage: "archivebox") }.withCustomInstrumentationConfig(.useControlName("Archive lead"))
                            }
                        } label: { Label("More",systemImage:"ellipsis") }
                            .accessibilityIdentifier("lead.more")
                            .disabled(archiving).withCustomInstrumentationConfig(.skipInstrumentation)
                    }
                    if session.can("activities:write") {
                        ToolbarItem(placement:.bottomBar) {
                            Button {
                                MobileTelemetry.action("Log call")
                                nav.present(.logCall(id))
                            } label: {
                                HStack {
                                    Image(systemName: "phone"); Text("Log call")
                                }
                            }.withCustomInstrumentationConfig(.useControlName("Select lead"), .doNotReportStateVariable)
                                .disabled(!lead.canContact).accessibilityIdentifier("lead.logCall").withCustomInstrumentationConfig(.useControlName("Log call"))
                        }
                    }
                    if #available(iOS 26, *) {
                        ToolbarSpacer(.flexible, placement: .bottomBar)
                    } else {
                        ToolbarItem(placement: .bottomBar) { Spacer() }
                    }
                    if session.can("tasks:write") {
                        ToolbarItem(placement:.bottomBar) {
                            Button {
                                MobileTelemetry.action("Set reminder")
                                nav.present(.reminder(id))
                            } label: {
                                HStack {
                                    Image(systemName: "bell"); Text("Set reminder")
                                }
                            }.withCustomInstrumentationConfig(.useControlName("Select lead"), .doNotReportStateVariable)
                                .accessibilityIdentifier("lead.reminder").withCustomInstrumentationConfig(.useControlName("Set reminder"))
                        }
                    }
                }
                .sheet(isPresented:$commenting) { NavigationStack { CommentForm(lead:lead) } }
            } else if let error {
                UnavailableStateView {
                    Label("Couldn’t load lead",systemImage:"exclamationmark.circle")
                } description: { Text(error) } actions: { Button("Retry") {
                    MobileTelemetry.action("Retry")
                    Task { await reload() }
                }.withCustomInstrumentationConfig(.useControlName("Retry")) }
            } else { ProgressView("Loading lead") }
        }
        .sheet(item: $editing, onDismiss: { Task { await reload() } }) { lead in
            NavigationStack { LeadEditor(lead: lead) }
        }
        .confirmationDialog("Archive this lead?", isPresented: $confirmingArchive, titleVisibility: .visible, presenting: archiveCandidate) { lead in
            Button("Archive lead", role: .destructive) {
                MobileTelemetry.action("Archive lead")
                Task { await archive(lead) }
            }.withCustomInstrumentationConfig(.useControlName("Archive lead"))
            Button("Cancel", role: .cancel) {
                MobileTelemetry.action("Cancel")
            }.withCustomInstrumentationConfig(.useControlName("Cancel"))
        } message: { lead in
            Text("Pending outreach for " + store.displayName(for: lead) + " will be cancelled. You can restore this lead from Archives.")
        }
        .repError($actionError)
        .navigationTitle("Lead").navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .task(id:id) { await reload() }
        .onValueChange(of:phase) { state in if state == .active { Task { await reload() } } }
    }

    private func archive(_ lead: RepLead) async {
        guard !archiving, session.can("leads:edit") else { return }
        archiving = true
        defer { archiving = false; archiveCandidate = nil }
        do {
            try await store.archiveLead(lead)
            nav.popToRoot()
        } catch {
            actionError = error.localizedDescription
            await reload()
        }
    }

    private func reload() async {
        if !store.isDemo { loaded = nil }
        error = nil
        do {
            try await store.loadDetail(id)
            unavailable = false
            loaded = id
            do {
                let fresh = try await store.tasks(forLead: id)
                try Task.checkCancellation()
                linkedTasks = fresh
                taskHistoryError = nil
            } catch {
                if !Task.isCancelled {
                    linkedTasks = []
                    taskHistoryError = "Linked tasks could not be loaded. " + error.localizedDescription
                }
            }
        }
        catch is CancellationError {}
        catch {
            if let e = error as? APIError, [401,403,404].contains(e.status) { unavailable = true }
            else if store.isDemo && store.lead(id) == nil { unavailable = true }
            else { self.error = error.localizedDescription }
        }
    }
}

struct BookScreen: View {
    @EnvironmentObject private var store: RepStore
    @EnvironmentObject private var nav: AppNavigation
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @State private var page = 0
    @State private var error: String?
    @State private var direction = 1
    private var index: [RepLead] {
        store.leads.sorted { store.displayName(for: $0).localizedCaseInsensitiveCompare(store.displayName(for: $1)) == .orderedAscending }
    }
    private var pageCount: Int { max(1,(index.count + 2)/3) }

    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:0) {
                Text("Lead index").font(.largeTitle.bold())
                Text("\(index.count) leads").font(.subheadline).foregroundStyle(.secondary).padding(.top,6)
                Divider().padding(.top,26)
                VStack(spacing:0) {
                    ForEach(Array(index.dropFirst(min(page,pageCount-1)*3).prefix(3))) { lead in
                        let name = store.displayName(for: lead)
                        HStack(spacing: 4) {
                            Button {
                                MobileTelemetry.action("Open lead from book")
                                nav.push(.lead(lead.id))
                            } label: {
                                HStack(alignment:.top) {
                                    RepMonogram(name: name, size: 32)
                                    VStack(alignment:.leading,spacing:6) {
                                        Text(name).font(.headline)
                                        Text(lead.company).font(.subheadline)
                                        Text(lead.stage).font(.footnote.weight(.medium)).foregroundStyle(.tint)
                                    }
                                    Spacer()
                                    Image(systemName:"chevron.right").font(.caption).foregroundStyle(.secondary)
                                }.contentShape(Rectangle()).padding(.vertical,17)
                            }.buttonStyle(.plain).withCustomInstrumentationConfig(.useControlName("Open lead from book"))
                            LeadCallButton(lead: lead, contacts: store.phoneContacts(for: lead),
                                           identifier: "leads.call", error: $error)
                        }
                        Divider()
                    }
                }.id(page)
                    .transition(reduceMotion ? .opacity : .asymmetric(insertion:.move(edge:direction > 0 ? .trailing : .leading).combined(with:.opacity),removal:.opacity))
                HStack {
                    Button {
                        MobileTelemetry.action("Previous sheet")
                        turn(-1)
                    } label: { Label("Previous sheet", systemImage: "chevron.left") }.disabled(page == 0).withCustomInstrumentationConfig(.useControlName("Previous sheet"))
                    Spacer()
                    Text("Sheet \(min(page+1,pageCount)) of \(pageCount)").font(.subheadline)
                    Spacer()
                    Button {
                        MobileTelemetry.action("Next sheet")
                        turn(1)
                    } label: { Label("Next sheet", systemImage: "chevron.right") }.disabled(page+1 >= pageCount).withCustomInstrumentationConfig(.useControlName("Next sheet"))
                }.labelStyle(.iconOnly).padding(.vertical,21)
                if store.nextLeadPage != nil {
                    Button("Load more leads") {
                        MobileTelemetry.action("Load more leads")
                        Task { do { try await store.loadMoreLeads() } catch { self.error = error.localizedDescription } }
                    }.withCustomInstrumentationConfig(.useControlName("Load more leads"))
                }
            }.padding(.horizontal,25).padding(.top,15)
        }
        .background(scheme == .dark ? Color(uiColor:.secondarySystemBackground) : Color(white:245/255))
        .navigationTitle("Book mode").navigationBarTitleDisplayMode(.inline)
        .repError($error)
        .simultaneousGesture(DragGesture(minimumDistance:45).onEnded { value in
            guard abs(value.translation.width) > 1.6 * abs(value.translation.height) else { return }
            let forward = value.translation.width < 0
            MobileTelemetry.action(forward ? "Swipe to next lead sheet" : "Swipe to previous lead sheet")
            turn(forward ? 1 : -1)
        })
    }
    private func turn(_ step: Int) {
        direction = step
        withAnimation(reduceMotion ? nil : .easeInOut(duration:0.23)) { page = min(max(page+step,0),pageCount-1) }
    }
}

struct LeadFilesScreen: View {
    let id: String
    @EnvironmentObject private var store: RepStore
    @Environment(\.scenePhase) private var phase
    @State private var files: [RepFile] = []
    @State private var loading = true
    @State private var error: String?
    @State private var preview: URL?
    @State private var clientFolder: URL?
    @EnvironmentObject private var session: AppSession
    @State private var choosingFile = false
    @State private var transfer: Task<Void, Never>?
    @State private var removal: RepFile?
    @State private var upload: Upload?
    private struct Upload { let name: String; let bytes: Data; let key = UUID() }
    private let allowedTypes: [UTType] = ["pdf","png","jpg","jpeg","gif","webp","txt","csv","doc","docx","xls","xlsx","ppt","pptx"].compactMap { UTType(filenameExtension:$0) }
    @State private var forbidden = false
    @State private var busy = false

    var body: some View {
        Group {
            if forbidden { RepUnavailable() }
            else {
                List {
                    if loading { ProgressView() }
                    if let upload {
                        Section {
                            LabeledContent("File",value:upload.name)
                            Button(busy ? "Uploading…" : "Upload") {
                                MobileTelemetry.action("Upload attachment")
                                transfer = Task { await send(upload) }
                            }.disabled(busy).withCustomInstrumentationConfig(.useControlName("Upload attachment"))
                            Button("Cancel",role:.cancel) {
                                MobileTelemetry.action("Cancel")
                                transfer?.cancel()
                                self.upload = nil
                            }.withCustomInstrumentationConfig(.useControlName("Cancel"))
                        }
                    }
                    Section {
                        ForEach(files) { file in
                            HStack(spacing:14) {
                                Image(systemName:"doc.text").font(.title2).foregroundStyle(.tint)
                                VStack(alignment:.leading,spacing:5) {
                                    Text(file.name).font(.body.weight(.medium))
                                    Text(file.size > 0 ? ByteCountFormatter.string(fromByteCount:Int64(file.size),countStyle:.file) : "Sample document")
                                        .font(.footnote).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Menu {
                                    if session.can("leads:edit") {
                                        Button("Delete attachment", role: .destructive) {
                                            MobileTelemetry.action("Delete attachment")
                                            removal = file
                                        }.withCustomInstrumentationConfig(
                                            .useControlName("Delete attachment"), .doNotReportStateVariable)
                                    }
                                    Button("Open file") {
                                        MobileTelemetry.action("Open file")
                                        Task { await open(file) }
                                    }.disabled(file.state != "Ready").withCustomInstrumentationConfig(.useControlName("Open file"))
                                } label: {
                                    Label("File actions", systemImage: "ellipsis")
                                }.labelStyle(.iconOnly).disabled(busy).withCustomInstrumentationConfig(.useControlName("File actions"))
                            }.padding(.vertical,9)
                        }
                        if files.isEmpty && !loading { Text("No files").foregroundStyle(.secondary) }
                    } header: {
                        if let lead = store.lead(id) { Text([store.displayName(for: lead),lead.company].filter { !$0.isEmpty }.joined(separator:" · ")) }
                    } footer: {
                        Label("Only people with access to this lead can open its files.",systemImage:"lock").font(.footnote)
                    }
                }.listStyle(.plain)
            }
        }.navigationTitle("Files")
        .refreshable {
            MobileTelemetry.action("Refresh lead files")
            await reload()
        }.task(id:id) { await reload() }
        .onValueChange(of:phase) { p in if p == .active { Task { await reload() } } }
        .toolbar {
            if !forbidden && session.can("leads:edit") {
                ToolbarItem { Button {
                    MobileTelemetry.action("Upload file")
                    choosingFile = true
                } label: { Label("Upload file", systemImage: "plus") }.disabled(busy).withCustomInstrumentationConfig(.useControlName("Upload file")) }
            }
        }
        .fileImporter(isPresented:$choosingFile,allowedContentTypes:allowedTypes) { result in
            do {
                let url = try result.get()
                MobileTelemetry.action("Choose lead attachment")
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                let handle = try FileHandle(forReadingFrom:url)
                defer { try? handle.close() }
                let limit = 8*1024*1024
                let data = try handle.read(upToCount:limit+1) ?? Data()
                guard !data.isEmpty, data.count <= limit else { error = "Choose a file between 1 byte and 8 MB."; return }
                upload = Upload(name:url.lastPathComponent,bytes:data)
            } catch { if (error as NSError).code != NSUserCancelledError { failure(error) } }
        }
            .confirmationDialog(
                "Delete attachment?", isPresented: Binding(get: { removal != nil }, set: { if !$0 { removal = nil } }),
                presenting: removal
            ) { file in
                Button("Delete attachment", role: .destructive) {
                    MobileTelemetry.action("Delete attachment")

                    Task { do { try await store.removeFile(file, leadID: id); await reload() } catch { failure(error) } }
                }.withCustomInstrumentationConfig(.useControlName("Delete attachment"), .doNotReportStateVariable)
                Button("Cancel", role: .cancel) {
                    MobileTelemetry.action("Cancel")
                }.withCustomInstrumentationConfig(.useControlName("Cancel"), .doNotReportStateVariable)
            }
        .quickLookPreview($preview)
            .onDisappear {
                transfer?.cancel(); clearPreview()
            }
        .repError($error)
    }
    private func send(_ selection: Upload) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            try await store.uploadFile(leadID:id,filename:selection.name,bytes:selection.bytes,key:selection.key)
            upload = nil
            await reload()
        } catch is CancellationError {
            if self.upload?.key == selection.key { self.upload = nil }
            await reload()
        } catch { failure(error) }
    }
    private func clearPreview() {
        preview = nil
        if let folder = clientFolder { try? FileManager.default.removeItem(at:folder); clientFolder = nil }
    }
    private func failure(_ error: Error) {
        if let e = error as? APIError, [401,403,404].contains(e.status) { clearPreview(); files = []; forbidden = true }
        else if !(error is CancellationError) { self.error = error.localizedDescription }
    }
    private func reload() async {
        loading = true
        defer { loading = false }
        do { files = try await store.files(for:id); forbidden = false }
        catch { failure(error) }
    }
    private func open(_ file: RepFile) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            let data: Data
            if let stored = try await store.fileBytes(for:id,file:file) { data = stored }
            else if store.isDemo {
                if file.name.hasSuffix(".pdf") {
                    data = UIGraphicsPDFRenderer(bounds:CGRect(x:0,y:0,width:595,height:842)).pdfData { context in
                        context.beginPage()
                        ("Northline Studio\nRevised proposal\n\nScope and pricing for the upcoming team review." as NSString)
                            .draw(in:CGRect(x:48,y:48,width:499,height:600),withAttributes:[.font:UIFont.systemFont(ofSize:18)])
                    }
                } else { data = Data("Anika requested a callback after the Northline Studio team review.".utf8) }
            } else { throw RepIssue.signedOut }
            clearPreview()
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
            try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
            clientFolder = dir
            let name = URL(fileURLWithPath:file.name).lastPathComponent
            guard !name.isEmpty, name != ".", name != ".." else { throw RepIssue.invalid }
            let url = dir.appendingPathComponent(name)
            try data.write(to:url,options:[.atomic,.completeFileProtection])
            preview = url
        } catch { failure(error) }
    }
}

struct JourneyScreen: View {
    let id: String
    @EnvironmentObject private var store: RepStore
    @State private var stage = ""
    @State private var changes: [RepJourney.Change] = []
    @State private var historyComplete = false
    @State private var loading = true
    @State private var unavailable = false
    @State private var error: String?
    var body: some View {
        Group {
            if unavailable { RepUnavailable() }
            else if loading { ProgressView("Loading journey") }
            else {
                List {
                    if let lead = store.lead(id) {
                        Section {
                            Text([store.displayName(for: lead),lead.company].filter { !$0.isEmpty }.joined(separator:" · ")).font(.footnote).foregroundStyle(.secondary)
                            Text(stage).font(.title.weight(.semibold))
                        } footer: { Text("Current sales stage") }
                    }
                    TrackedDisclosure("Toggle workspace stages", title: Text("Workspace stages")) {
                        ForEach(store.fields["stage"] ?? [],id:\.self) { Text($0) }
                    }
                    Section("Stage history") {
                        ForEach(changes) { change in
                            VStack(alignment:.leading,spacing:5) {
                                Text([change.from,change.to].compactMap { $0 }.joined(separator:" → "))
                                Text(change.createdAt.formatted()).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        if changes.isEmpty { Text("No recorded changes").font(.headline) }
                        if !historyComplete { Text("Earlier stages and their dates are unknown.").font(.subheadline).foregroundStyle(.secondary) }
                    }
                }
            }
        }.navigationTitle("Lead journey").task(id:id) { await reload() }.refreshable {
            MobileTelemetry.action("Refresh lead journey")
            await reload()
        }.repError($error)
    }
    private func reload() async {
        do { (stage,changes,historyComplete) = try await store.journey(for:id); unavailable = false }
        catch let e as APIError where [401,403,404].contains(e.status) { changes = []; unavailable = true }
        catch { if !(error is CancellationError) { self.error = error.localizedDescription } }
        loading = false
    }
}
