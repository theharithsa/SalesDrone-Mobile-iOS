import Dynatrace
import SwiftUI
import UniformTypeIdentifiers

private struct ArchivedEntry: Decodable, Identifiable {
    let id, name, stage: String
    let company, archivedAt: String?
    let version: Int

}

struct WorkspaceArchives: View {
    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var rep: RepStore
    @State private var restore: ArchivedEntry?
    @State private var revision = 0
    @State private var busy = false
    @State private var error: String?
    @State private var keys: [String: UUID] = [:]

    var body: some View {
        List {
            Section {
                if session.mode == .demo {
                    let entries = rep.archivedDemoLeads.map {
                        ArchivedEntry(id: $0.id, name: $0.name, stage: $0.stage, company: $0.company, archivedAt: $0.archivedAt, version: $0.version)
                    }
                    ForEach(entries, content: row)
                    if entries.isEmpty { Text("No archived leads").foregroundStyle(.secondary) }
                } else {
                    WorkspacePages(path: "/archived-leads", revision: revision, empty: "No archived leads.", row: row)
                }
            } footer: { Text("Restoring a lead keeps its history. Cancelled reminders stay cancelled.") }
            if let error { Text(error).foregroundStyle(.secondary) }
        }
        .navigationTitle("Archives")
        .confirmationDialog("Restore archived lead?", isPresented: Binding(get: { restore != nil }, set: { if !$0 { restore = nil } }), presenting: restore) { item in
            Button("Restore \(item.name)") {
                MobileTelemetry.action("Confirm restore lead")
                Task { await restoreLead(item) }
            }.withCustomInstrumentationConfig(.useControlName("Confirm restore lead"))
            Button("Cancel", role: .cancel) {
                MobileTelemetry.action("Cancel")
            }.withCustomInstrumentationConfig(.useControlName("Cancel"))
        }
        .refreshable {
            MobileTelemetry.action("Refresh archives")
            revision += 1
        }
    }

    private func row(_ item: ArchivedEntry) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 6) {
                Text(item.name).font(.title3.weight(.semibold))
                Text([item.company, item.stage].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")).font(.subheadline)
                Text(workspaceDate(item.archivedAt).map { "Archived " + $0.formatted(date: .abbreviated, time: .omitted) } ?? "Archive date unknown")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            NavigationLink {
                WorkspaceLoad(load: {
                    if let record = rep.archivedDemoLeads.first(where: { $0.id == item.id }) { return record }
                    guard let api = session.api else { throw WorkspaceIssue.offline }
                    let record: RepLead = try await api.request("/leads/" + rep.segment(item.id))
                    return record
                }) { record in
                    List {
                        Section(record.name) {
                            Text(record.company); Text(record.stage);
                            ForEach(rep.phoneContacts(for: record)) { contact in
                                LabeledContent(contact.label, value: contact.value)
                            }
                        }
                        LeadAttributes(lead: record, readOnly: true)
                        Section("Conversation") {
                            CRMCollection(path: "/leads/" + record.id + "/activities") { event in
                                Text(event["notes"].string.nonempty ?? event["outcome"].string)
                            }
                        }
                    }
                }.navigationTitle("Archived lead")
            } label: {
                Image(systemName: "info.circle").accessibilityLabel("Inspect archived lead")
            }.withCustomInstrumentationConfig(.useControlName("Open report"), .doNotReportStateVariable)
            Spacer()
            if session.can("leads:edit") {
                Menu {
                    Button("Restore lead") {
                        MobileTelemetry.action("Restore lead")
                        restore = item
                    }.withCustomInstrumentationConfig(.useControlName("Restore lead"))
                } label: { Label("Actions for " + item.name, systemImage: "ellipsis") }.labelStyle(.iconOnly).disabled(busy).withCustomInstrumentationConfig(.useControlName("Archived lead actions"))
            }
        }.padding(.vertical, 6)
    }

    private func restoreLead(_ item: ArchivedEntry) async {
        guard !busy else { return }
        busy = true; error = nil
        defer { busy = false }
        do {
            if session.mode == .demo {
                try rep.restoreDemoLead(id: item.id)
            } else {
                guard let api = session.api else { throw WorkspaceIssue.offline }
                let operation = "\(item.id)-\(item.version)"
                let key = keys[operation] ?? UUID(); keys[operation] = key
                let _: APIEmpty = try await api.request("/leads/\(item.id)/restore", method: "POST", body: ["expectedVersion": item.version], idempotencyKey: key)
                keys[operation] = nil
                revision += 1
                await rep.refresh()
            }
        } catch { self.error = error.localizedDescription }
    }
}

struct ReportDocument: FileDocument {
    static let readableContentTypes = [UTType.salesDroneWorkbook, UTType.commaSeparatedText, UTType.json]
    var content: Data
    init(_ content: Data) { self.content = content }
    init(configuration: ReadConfiguration) throws {
        content = configuration.file.regularFileContents ?? Data()
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: content)
    }
}

private struct ReportPage: Decodable {
    struct Column: Decodable { let key, label: String }
    enum Cell: Decodable {
        case text(String), number(Double)
        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let text = try? container.decode(String.self) { self = .text(text) }
            else { self = .number(try container.decode(Double.self)) }
        }
        var value: String { switch self { case .text(let s): s; case .number(let d): d.formatted(.number.locale(Locale(identifier: "en_US_POSIX")).grouping(.never)) } }
    }
    struct Row: Decodable { let id: String; let version: Int; let values: [Cell] }
    struct Comment: Decodable { let leadId, text, createdAt: String }
    let rows: [Row], columns: [Column], comments: [Comment]?
    let nextCursor: String?
    let policyVersion: Int
}

struct WorkspaceReport: View {
    var directory = LeadCriteria()
    var initialStage = ""
    var mine: String?

    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var rep: RepStore
    @State private var selected: Set<String> = ["name", "company", "phone", "stage"]
    @State private var stage = ""
    @State private var source = ""
    @State private var comments = true
    @State private var busy = false
    @State private var exporting = false
    @State private var excel = true
    @State private var document: ReportDocument?
    @State private var error: String?
    private var columns: [(String, String)] {
        let builtIn = [
            "name", "company", "phone", "stage", "source", "email", "location", "zone", "enquiryDate", "legacyStatus", "assignedToUid",
            "latestComment", "comments", "lastCallOutcome", "lastContactAt", "doNotContact", "needsReview", "createdAt",
        ]
        let activeCustom = rep.fieldConfig?.customFields?.filter { !$0.deleted } ?? []
        let allowed = builtIn + activeCustom.map(\.id)
        var seen = Set<String>()
        return ((rep.fieldConfig?.fieldOrder ?? []) + allowed).filter {
            allowed.contains($0) && rep.fieldConfig?.hiddenFields?.contains($0) != true && seen.insert($0).inserted
        }.map { key in
            (key, activeCustom.first { $0.id == key }?.label ?? rep.fieldConfig?.labels?[key] ?? CSVInput.label(key))
        }
    }

    var body: some View {
        Form {
            Section("Filters") {
                TextField("Sales stage", text: $stage).trackInputFocus("Focus report stage filter")
                TextField("Enquiry source", text: $source).trackInputFocus("Focus report source filter")
            }
            Section { Picker("Format", selection: $excel.trackingSelection("Format")) { Text("Excel workbook").tag(true); Text("CSV").tag(false) }.withCustomInstrumentationConfig(.useControlName("Format"), .doNotReportStateVariable) }
            Section("Columns") {
                ForEach(columns, id: \.0) { column in
                    let (key, name) = column
                    Button {
                        MobileTelemetry.action("Choose export column")
                        if selected.contains(key) { selected.remove(key) } else { selected.insert(key) }
                    } label: {
                        HStack { Text(name).foregroundStyle(.primary); Spacer(); if selected.contains(key) { Image(systemName: "checkmark") } }
                    }.accessibilityValue(selected.contains(key) ? "Selected" : "Unselected").withCustomInstrumentationConfig(.useControlName("Choose export column"))
                }
            }
            Section {
                Toggle("Include recorded comments", isOn: $comments.trackingSelection("Include recorded comments")).withCustomInstrumentationConfig(.useControlName("Include recorded comments"), .doNotReportStateVariable)
            } footer: { Text("Each comment gets its own column in date order.") }
            if let error { Text(error).foregroundStyle(.secondary) }
        }.disabled(busy).navigationTitle("Export leads").onAppear {
            if stage.isEmpty { stage = initialStage }; if source.isEmpty { source = directory.source }
        }
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(busy ? "Preparing…" : "Export") {
                    MobileTelemetry.action("Export leads")
                    Task { await export() }
                }.disabled(selected.isEmpty || busy).withCustomInstrumentationConfig(.useControlName("Export leads"))
            }
        }
        .fileExporter(isPresented: $exporting, document: document, contentType: excel ? .salesDroneWorkbook : .commaSeparatedText, defaultFilename: "SalesDrone leads") { result in
            if case .success = result { MobileTelemetry.action("Save exported report") }
            if case .failure(let failure) = result { error = failure.localizedDescription }
            document = nil
        }
    }

    private func export() async {
        guard !busy, session.canExport else { return }
        busy = true; error = nil
        defer { busy = false }
        do {
            let ordered = columns.filter { selected.contains($0.0) }
            var heading = ordered.map(\.1)
            var values: [(fields: [String], notes: [String], id: String, version: Int)] = []
            if session.mode == .demo {
                for lead in rep.leads
                where directory.matches(lead) && (mine == nil || mine == lead.assignedToUid)
                    && (stage.isEmpty || lead.stage.localizedCaseInsensitiveCompare(stage) == .orderedSame)
                    && (source.isEmpty || lead.source.localizedCaseInsensitiveCompare(source) == .orderedSame)
                {

                    let notes = comments ? rep.activities.filter { $0.leadId == lead.id && $0.type.lowercased() == "note" }.sorted { $0.createdAt < $1.createdAt }.map(\.notes) : []
                    values.append(
                        (
                            ordered.map { column in
                                if column.0 == "createdAt" { return lead.createdAt?.ISO8601Format() ?? "" }
                                if case .selections(let list) = lead.customFields[column.0], let bytes = try? JSONEncoder().encode(list)
                                {
                                    return String(decoding: bytes, as: UTF8.self)
                                }
                                return LeadCriteria.values(lead, column.0).joined(separator: ", ")
                            }, notes, lead.id, lead.version
                        ))
                }
            } else {
                struct Request: Encodable {
                    let columns: [String]; let stage, source, assignedToUid, search, field: String?; let filters: [LeadCondition];
                    let includeComments: Bool; let cursor: String?
                }
                guard let api = session.api else { throw WorkspaceIssue.offline }
                var cursor: String?
                var seen = Set<String>()
                var policy: Int?
                repeat {
                    let request = Request(
                        columns: ordered.map(\.0), stage: stage.isEmpty ? nil : stage, source: source.nonempty,
                        assignedToUid: directory.owner.nonempty, search: directory.term.nonempty, field: directory.searchField,
                        filters: directory.conditions
                            + (mine.map { [LeadCondition(field: "assignedToUid", op: "equals", value: $0)] } ?? []),
                        includeComments: comments, cursor: cursor)
                    let page: ReportPage = try await api.request("/leads/export", method: "POST", body: request, idempotencyKey: UUID())
                    guard policy == nil || page.policyVersion == policy else { throw WorkspaceIssue.message("Workspace access changed. Start the export again.") }
                    policy = page.policyVersion; heading = page.columns.map(\.label)
                    let grouped = Dictionary(grouping: page.comments ?? [], by: \.leadId)
                    for row in page.rows {
                        let notes = (grouped[row.id] ?? []).sorted { $0.createdAt < $1.createdAt }.map(\.text)
                        values.append((row.values.map(\.value), notes, row.id, row.version))
                        guard values.count <= 10000 else { throw WorkspaceIssue.message("Narrow the report to 10,000 leads.") }
                    }
                    cursor = page.nextCursor
                    if let cursor, !seen.insert(cursor).inserted { throw WorkspaceIssue.message("The report could not advance to its next page.") }
                    try Task.checkCancellation()
                } while cursor != nil
            }
            let count = values.map { $0.notes.count }.max() ?? 0
            heading += (0..<count).map { "Comment \($0 + 1)" }
            heading += ["SalesDrone lead ID", "SalesDrone version"]
            let fieldKeys = ordered.map(\.0) + Array(repeating: "recordedComment", count: count) + ["leadId", "leadVersion"]
            let records =
                [heading]
                + values.map { row in
                    row.fields + row.notes + Array(repeating: "", count: count - row.notes.count) + [row.id, String(row.version)]
                }
            if excel {
                let bytes = try await Task.detached(priority: .userInitiated) { try ExcelWorkbook.write(records, fieldKeys: fieldKeys) }
                    .value
                document = ReportDocument(bytes)
            } else {
                let csv = records.map { $0.map(csvCell).joined(separator: ",") }.joined(separator: "\r\n")
                document = ReportDocument(Data(csv.utf8))
            }
            exporting = true
        } catch { self.error = error.localizedDescription }
    }

    private func csvCell(_ value: String) -> String {
        let first = value.trimmingCharacters(in: .whitespacesAndNewlines).first
        let safe = first.map { "=+-@".contains($0) } == true ? "'" + value : value
        return "\"" + safe.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}

