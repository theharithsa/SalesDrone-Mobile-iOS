import Dynatrace
import SwiftUI

private enum WorksheetValue: Decodable {
    case text(String), number(Double), flag(Bool), array([WorksheetValue]), object([String: WorksheetValue]), empty

    init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer()
        if value.decodeNil() { self = .empty }
        else if let text = try? value.decode(String.self) { self = .text(text) }
        else if let flag = try? value.decode(Bool.self) { self = .flag(flag) }
        else if let number = try? value.decode(Double.self) { self = .number(number) }
        else if let list = try? value.decode([WorksheetValue].self) { self = .array(list) }
        else { self = .object(try value.decode([String: WorksheetValue].self)) }
    }
    var display: String {
        switch self {
        case .text(let text): return text.isEmpty ? "Empty" : text
        case .flag(let flag): return flag ? "Yes" : "No"
        case .number(let number): return String(format: "%.15g", number)
        case .array(let list): return list.map(\.display).joined(separator: ", ")
        case .object(let entries): return entries.keys.sorted().compactMap { key in entries[key].map { "\(key) · \($0.display)" } }.joined(separator: "\n")
        case .empty: return "Empty"
        }
    }
}

struct ImportRecord: Decodable, Identifiable {
    struct Candidate: Decodable, Identifiable { let id: String; let name, phone, email, company: String?; let archived: Bool? }
    struct Lead: Decodable { let name, phone, email: String? }
    struct Difference: Decodable {
        let key: String
        let sourceColumn, label: String?
        fileprivate let previous, current, incoming: WorksheetValue?
        let conflict: Bool?
    }
    let index: Int
    let sourceRow: Int?
    let classification, decision, reason, error, outcome, leadId, suppliedLeadId: String?
    let row: Lead?
    let candidates: [Candidate]?
    let changes, commentChanges: [Difference]?
    let clearFields, incomingFields, mapped: [String]?
    let relatedSourceRows: [Int]?
    var id: Int { index }
    var rowNumber: Int { sourceRow ?? index + 1 }
    fileprivate var differences: [(key: String, difference: Difference)] {
        (changes ?? []).map { ($0.key, $0) } + (commentChanges ?? []).map { ("comment:" + $0.key, $0) }
    }
    var canAccept: Bool { ["New", "Update", "Unchanged", "Duplicate"].contains(classification ?? "") }
    var canCreate: Bool { classification == "Conflict" && (suppliedLeadId ?? "").isEmpty }
    var optionalFields: [String] {
        guard ["Update", "Unchanged"].contains(classification ?? "") else { return [] }
        return (mapped ?? []).filter { !["name", "enquiryDate", "stage", "countryCode"].contains($0) }
    }
}

struct RowDecision: Encodable, Equatable {
    let expectedVersion: Int
    let action: String
    var leadId: String?
    var incomingFields: [String]?
    var clearFields: [String]?
}

struct ImportSelection: Equatable {
    var incoming, clear: Set<String>
    var target: String
    init(_ row: ImportRecord) {
        incoming = Set(row.incomingFields ?? row.differences.filter { $0.difference.conflict != true }.map(\.key))
        clear = Set(row.clearFields ?? [])
        incoming.subtract(clear)
        target = row.leadId ?? ""
    }
    func decision(action: String, version: Int) -> RowDecision {
        switch action {
        case "accept": return .init(expectedVersion: version, action: action, incomingFields: incoming.subtracting(clear).sorted(), clearFields: clear.sorted())
        case "match": return .init(expectedVersion: version, action: action, leadId: target.trimmingCharacters(in: .whitespacesAndNewlines))
        default: return .init(expectedVersion: version, action: action)
        }
    }
}

struct ImportRows: View {
    @State var job: ImportJobRecord
    let changed: (ImportJobRecord) -> Void
    @State private var selected: ImportRecord?
    var body: some View {
        List {
            WorkspacePages(path: "/imports/\(job.id)/rows", revision: job.version ?? 0, empty: "No reviewed rows.") { (record: ImportRecord) in
                Button {
                    MobileTelemetry.action("Open import row")
                    selected = record
                } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        LabeledContent(record.row?.name ?? "Row \(record.rowNumber)", value: record.outcome ?? record.classification ?? "Preparing")
                        Text([record.error ?? record.reason, record.decision?.capitalized].compactMap { $0 }.joined(separator: " · ")).font(.footnote).foregroundStyle(.secondary)
                    }.padding(.vertical, 4)
                }.buttonStyle(.plain).withCustomInstrumentationConfig(.useControlName("Open import row"))
            }
        }.navigationTitle("Review rows")
        .sheet(item: $selected) { row in
            NavigationStack {
                ImportRowEditor(row: row, job: job) { refreshed in
                    job = refreshed
                    changed(refreshed)
                }
            }
        }
    }
}

private struct ImportRowEditor: View {
    @EnvironmentObject private var session: AppSession
    @Environment(\.dismiss) private var dismiss
    @State private var row: ImportRecord
    @State private var job: ImportJobRecord
    @State private var selection: ImportSelection
    @State private var error: String?
    @State private var busy = false
    @State private var confirmCreate = false
    @State private var confirmClear = false
    @State private var lastDecision: RowDecision?
    @State private var key = UUID()
    @State private var needsReload = false
    let changed: (ImportJobRecord) -> Void

    init(row: ImportRecord, job: ImportJobRecord, changed: @escaping (ImportJobRecord) -> Void) {
        _row = State(initialValue: row); _job = State(initialValue: job)
        _selection = State(initialValue: ImportSelection(row)); self.changed = changed
    }
    private var editable: Bool {
        session.can("imports:write") && job.status == "Preview" && row.outcome == nil && row.index >= (job.offset ?? 0) && row.classification != "Invalid" && !needsReload
    }

    var body: some View {
        Form {
            Section {
                if let name = row.row?.name { Text(name).font(.title3.weight(.semibold)) }
                LabeledContent("Status", value: row.outcome ?? row.classification ?? "Preparing")
                if let detail = row.error ?? row.reason { Text(detail).font(.subheadline) }
                if let contact = row.row?.phone ?? row.row?.email, !contact.isEmpty { Text(contact).font(.footnote) }
                if let related = row.relatedSourceRows, related.count > 1 {
                    LabeledContent("Overlapping rows", value: related.map(String.init).joined(separator: ", "))
                }
            }
            if editable, job.duplicateMode == "update", row.classification == "Conflict" {
                Section("Match to an accessible lead") {
                    ForEach((row.candidates ?? []).filter { $0.archived != true }) { candidate in
                        Button {
                            MobileTelemetry.action("Choose candidate lead")
                            selection.target = candidate.id
                        } label: {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(candidate.name ?? "Unnamed lead").font(.headline)
                                    Text([candidate.company, candidate.phone, candidate.email].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")).font(.footnote).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if selection.target == candidate.id { Image(systemName: "checkmark") }
                            }
                        }.buttonStyle(.plain).withCustomInstrumentationConfig(.useControlName("Choose candidate lead"))
                    }
                    TextField("SalesDrone lead ID", text: $selection.target).trackInputFocus("Focus import match ID").textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button("Compare selected lead") {
                        MobileTelemetry.action("Compare selected lead")
                        Task { await submit("match") }
                    }
                        .disabled(!validTarget).withCustomInstrumentationConfig(.useControlName("Compare selected lead"))
                }
            }
            if !row.differences.isEmpty {
                Section {
                    ForEach(row.differences, id: \.key) { field in
                        let (key, difference) = field
                        Toggle(isOn: Binding(get: { selection.incoming.contains(key) }, set: { enabled in
                            if enabled { selection.incoming.insert(key); selection.clear.remove(key) }
                            else { selection.incoming.remove(key) }
                        }).trackingSelection("Choose workbook value")) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(difference.label ?? difference.sourceColumn ?? CSVInput.label(key)).font(.headline)
                                if difference.conflict == true { Label("Needs your decision", systemImage: "exclamationmark.circle").font(.footnote) }
                                if let previous = difference.previous { Text("Previous import · " + previous.display).font(.footnote) }
                                Text("Current · " + (difference.current?.display ?? "Empty")).font(.footnote)
                                Text("Workbook · " + (difference.incoming?.display ?? "Empty")).font(.footnote)
                            }
                        }.disabled(!editable).withCustomInstrumentationConfig(.useControlName("Choose workbook value"), .doNotReportStateVariable)
                    }
                } header: { Text("Use workbook values") } footer: { Text("Unselected values keep their current contents.") }
            }
            if editable, !row.optionalFields.isEmpty {
                TrackedDisclosure("Toggle clearable import fields", title: Text("Clear optional values")) {
                    ForEach(row.optionalFields, id: \.self) { key in
                        Toggle(CSVInput.label(key), isOn: Binding(get: { selection.clear.contains(key) }, set: { enabled in
                            if enabled { selection.clear.insert(key); selection.incoming.remove(key) }
                            else { selection.clear.remove(key) }
                        }).trackingSelection("Choose field to clear")).withCustomInstrumentationConfig(.useControlName("Choose field to clear"), .doNotReportStateVariable)
                    }
                }
            }
            if editable {
                Section {
                    if row.canAccept {
                        Button(row.classification == "Duplicate" ? "Confirm skip" : "Accept selected changes") {
                            MobileTelemetry.action("Confirm import decision")
                            if selection.clear.isEmpty { Task { await submit("accept") } } else { confirmClear = true }
                        }.withCustomInstrumentationConfig(.useControlName("Confirm import decision"))
                    }
                    if row.canCreate { Button("Create a separate lead") {
                        MobileTelemetry.action("Create a separate lead")
                        confirmCreate = true
                    }.withCustomInstrumentationConfig(.useControlName("Create a separate lead")) }
                    Button("Skip this row") {
                        MobileTelemetry.action("Skip this row")
                        Task { await submit("skip") }
                    }.withCustomInstrumentationConfig(.useControlName("Skip this row"))
                }
            }
            if let error { Section { Text(error); Button("Reload comparison") {
                MobileTelemetry.action("Reload comparison")
                Task { await reload() }
            }.withCustomInstrumentationConfig(.useControlName("Reload comparison")) } }
        }.disabled(busy).interactiveDismissDisabled(busy)
        .navigationTitle("Row \(row.rowNumber)").navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("Done") {
            MobileTelemetry.action("Done")
            dismiss()
        }.disabled(busy).withCustomInstrumentationConfig(.useControlName("Done")) }
        .confirmationDialog("Create a separate lead for this row?", isPresented: $confirmCreate) {
            Button("Create separate lead") {
                MobileTelemetry.action("Create separate lead")
                Task { await submit("create") }
            }.withCustomInstrumentationConfig(.useControlName("Create separate lead"))
        }
        .confirmationDialog("Clear the selected values when this import is committed?", isPresented: $confirmClear) {
            Button("Approve clearing values", role: .destructive) {
                MobileTelemetry.action("Approve clearing values")
                Task { await submit("accept") }
            }.withCustomInstrumentationConfig(.useControlName("Approve clearing values"))
        }
    }

    private var validTarget: Bool {
        let id = selection.target.trimmingCharacters(in: .whitespacesAndNewlines)
        return !id.isEmpty && id.count <= 150 && id.unicodeScalars.allSatisfy { CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_.:-").contains($0) }
    }

    private func submit(_ action: String) async {
        guard !busy, editable, let api = session.api, let version = job.version else { return }
        let request = selection.decision(action: action, version: version)
        if lastDecision != request { key = UUID(); lastDecision = request }
        busy = true; error = nil
        defer { busy = false }
        do {
            job = try await api.request("/imports/\(job.id)/rows/\(row.index)", method: "PATCH", body: request, idempotencyKey: key)
            changed(job)
            if action == "match" {
                needsReload = true
                try await fetchRow(using: api)
            } else { dismiss() }
        } catch {
            self.error = error.localizedDescription
            if let issue = error as? APIError {
                if [401,403,404].contains(issue.status) { dismiss() }
                if issue.code == "STALE_VERSION" || issue.code == "IMPORT_STATE" { needsReload = true }
            }
        }
    }
    private func reload() async {
        guard !busy, let api = session.api else { return }
        busy = true; error = nil
        defer { busy = false }
        do {
            let current: ImportJobRecord = try await api.request("/imports/\(job.id)")
            job = current; changed(current)
            try await fetchRow(using: api)
        } catch { self.error = error.localizedDescription }
    }
    private func fetchRow(using api: SalesDroneAPI) async throws {
        var cursor: String?, seen = Set<String>()
        repeat {
            var query = [URLQueryItem(name: "limit", value: "30")]
            if let cursor { query.append(.init(name: "cursor", value: cursor)) }
            let page: WorkspacePage<ImportRecord> = try await api.request("/imports/\(job.id)/rows", query: query)
            if let fresh = page.items.first(where: { $0.index == row.index }) {
                row = fresh; selection = .init(fresh); lastDecision = nil; needsReload = false; return
            }
            cursor = page.nextCursor
            if let cursor, !seen.insert(cursor).inserted { throw WorkspaceIssue.message("The import rows could not be refreshed.") }
        } while cursor != nil
        throw WorkspaceIssue.message("This row is no longer available.")
    }
}
