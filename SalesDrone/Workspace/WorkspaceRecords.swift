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

private struct ReportDocument: FileDocument {
    static let readableContentTypes = [UTType.salesDroneWorkbook, UTType.commaSeparatedText]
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
    struct Row: Decodable { let id: String; let values: [Cell] }
    struct Comment: Decodable { let leadId, text, createdAt: String }
    let rows: [Row], columns: [Column], comments: [Comment]?
    let nextCursor: String?
    let policyVersion: Int
}

struct WorkspaceReport: View {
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
    private let columns = [("name", "Customer name"), ("company", "Company name"), ("phone", "Phone number"), ("stage", "Sales stage"), ("source", "Enquiry source"), ("email", "Email")]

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
        }.disabled(busy).navigationTitle("Export leads")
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
            var values: [(fields: [String], notes: [String])] = []
            if session.mode == .demo {
                for lead in rep.leads where (stage.isEmpty || lead.stage.localizedCaseInsensitiveCompare(stage) == .orderedSame) && (source.isEmpty || lead.source.localizedCaseInsensitiveCompare(source) == .orderedSame) {
                    let data = ["name": lead.name, "company": lead.company, "phone": lead.phone, "stage": lead.stage, "source": lead.source, "email": lead.email]
                    let notes = comments ? rep.activities.filter { $0.leadId == lead.id && $0.type.lowercased() == "note" }.sorted { $0.createdAt < $1.createdAt }.map(\.notes) : []
                    values.append((ordered.map { data[$0.0] ?? "" }, notes))
                }
            } else {
                struct Request: Encodable { let columns: [String]; let stage, source: String?; let includeComments: Bool; let cursor: String? }
                guard let api = session.api else { throw WorkspaceIssue.offline }
                var cursor: String?
                var seen = Set<String>()
                var policy: Int?
                repeat {
                    let request = Request(columns: ordered.map(\.0), stage: stage.isEmpty ? nil : stage, source: source.isEmpty ? nil : source, includeComments: comments, cursor: cursor)
                    let page: ReportPage = try await api.request("/leads/export", method: "POST", body: request, idempotencyKey: UUID())
                    guard policy == nil || page.policyVersion == policy else { throw WorkspaceIssue.message("Workspace access changed. Start the export again.") }
                    policy = page.policyVersion; heading = page.columns.map(\.label)
                    let grouped = Dictionary(grouping: page.comments ?? [], by: \.leadId)
                    for row in page.rows {
                        let notes = (grouped[row.id] ?? []).sorted { $0.createdAt < $1.createdAt }.map(\.text)
                        values.append((row.values.map(\.value), notes))
                    }
                    cursor = page.nextCursor
                    if let cursor, !seen.insert(cursor).inserted { throw WorkspaceIssue.message("The report could not advance to its next page.") }
                    try Task.checkCancellation()
                } while cursor != nil
            }
            let count = values.map { $0.notes.count }.max() ?? 0
            heading += (0..<count).map { "Comment \($0 + 1)" }
            let records = [heading] + values.map { $0.fields + $0.notes + Array(repeating: "", count: count - $0.notes.count) }
            if excel {
                let bytes = try await Task.detached(priority: .userInitiated) { try ExcelWorkbook.write(records) }.value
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

