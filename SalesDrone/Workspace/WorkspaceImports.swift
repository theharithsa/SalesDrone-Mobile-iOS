import Dynatrace
import SwiftUI
import UniformTypeIdentifiers

private struct MappedImportRow: Encodable {
    let fields: [String: String]
    let comments: [ImportColumnSetup.Comment]
    private struct Key: CodingKey {
        let stringValue: String
        var intValue: Int? { nil }
        init(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { return nil }
    }
    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: Key.self)
        try values.encode(comments, forKey: Key(stringValue: "importComments"))
        for (name, value) in fields {
            let key = Key(stringValue: name)
            if name == "sourceRow", let index = Int(value) { try values.encode(index, forKey: key) }
            else { try values.encode(value, forKey: key) }
        }
    }
}

struct ImportJobRecord: Decodable, Identifiable {
    let id, filename, status: String
    let total, imported, invalid: Int
    let formatVersion, version, pending, reviewOffset, offset: Int?
    let duplicateMode, createdByUid: String?

    func canReadErrors(uid: String?, scope: String?) -> Bool {
        guard let uid, invalid > 0, status != "DetailsDeleted" else { return false }
        return scope == "all" || createdByUid == uid
    }
}

struct WorkspaceImports: View {
    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var rep: RepStore
    @State private var table: [[String]] = []
    @State private var mapping: [Int: String] = [:]
    @State private var header = 0
    @State private var setup = ImportColumnSetup()
    @State private var confirmSetup = false
    @State private var currentSheet = "CSV"
    @State private var duplicateMode = "skip"
    @State private var dateOrder = "DMY"
    @State private var statusField = "none"
    @State private var statusMap: [String: String] = [:]
    @State private var sourceImportID = ""
    @State private var fieldNotes: [Int: String] = [:]
    private var availableColumns: [String] { CSVInput.fields + (rep.fieldConfig?.customFields?.filter { !$0.deleted }.map(\.id) ?? []) }
    private func columnLabel(_ key: String) -> String {
        rep.fieldConfig?.customFields?.first { $0.id == key }?.label ?? rep.fieldConfig?.labels?[key] ?? CSVInput.label(key)
    }
    @State private var workbookBytes: Data?
    @State private var sheets: [ImportedSheet] = []
    @State private var date1904 = false
    @State private var actionKeys: [String: UUID] = [:]
    @State private var mappingError: String?
    @State private var rows: [[String: String]] = []
    @State private var filename = ""
    @State private var chooseFile = false
    @State private var showHistory = false
    @State private var job: ImportJobRecord?
    @State private var busy = false
    @State private var error: String?
    @State private var demoPreview = false
    @State private var demoImported = 0
    @State private var fileKey = UUID()
    @State private var confirmation = false

    var body: some View {
        Form {
            if session.can("imports:write") {
                Section {
                    ImportTemplate()
                    if !filename.isEmpty {
                        Label {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(filename).font(.headline)
                                Text("\(rows.count) rows").font(.footnote).foregroundStyle(.secondary)
                            }
                        } icon: { Image(systemName: "tablecells").font(.title2).foregroundStyle(.tint) }
                    }
                    Button {
                        MobileTelemetry.action("Choose spreadsheet")
                        chooseFile = true
                    } label: { Label("Choose spreadsheet", systemImage: "folder") }.withCustomInstrumentationConfig(.useControlName("Choose spreadsheet"))
                } footer: { Text(session.mode == .demo ? "Include a name and phone number. Company, email and source are optional." : "Include a name and a phone number or email. Company and source are optional.") }
                if !table.isEmpty {
                    Section("Worksheet") {
                        if sheets.count > 1 {
                            Picker("Sheet", selection: Binding(get: { currentSheet }, set: { name in Task { await switchSheet(name) } }).trackingSelection("Sheet")) {
                                ForEach(sheets) { sheet in
                                    Text(sheet.name).tag(sheet.name)
                                }
                            }.withCustomInstrumentationConfig(.useControlName("Sheet"), .doNotReportStateVariable)
                        } else { LabeledContent("Sheet", value: currentSheet) }
                        Stepper("Header row · \(header + 1)", value: $header.trackingSelection("Choose header row"), in: 0...max(0, table.count - 1)).withCustomInstrumentationConfig(.useControlName("Choose header row"), .doNotReportStateVariable)
                    }
                    Section("Interpret spreadsheet") {
                        Picker("Date order", selection: $dateOrder.trackingSelection("Date order")) {
                            Text("Day / month / year").tag("DMY"); Text("Month / day / year").tag("MDY")
                        }.withCustomInstrumentationConfig(.useControlName("Date order"), .doNotReportStateVariable)
                        Picker("Map imported status to", selection: $statusField.trackingSelection("Map imported status to")) {
                            Text("Ignore legacy status").tag("none")
                            ForEach(
                                ["legacyStatus", "stage", "source", "location", "zone"]
                                    + (rep.fieldConfig?.customFields?.filter { !$0.deleted && ["select", "text"].contains($0.type) }.map(\.id) ?? []),
                                id: \.self
                            ) { Text(columnLabel($0)).tag($0) }
                        }.withCustomInstrumentationConfig(.useControlName("Map imported status to"), .doNotReportStateVariable)
                        if statusField != "none" {
                            ForEach(Array(Set(rows.compactMap { $0["legacyStatus"]?.nonempty })).sorted(), id: \.self) { value in
                                TextField(
                                    value, text: Binding(get: { statusMap[value] ?? "" }, set: { statusMap[value] = $0.nonempty })
                                ).trackInputFocus("Focus import input")
                            }
                        }
                        if session.isAdmin {
                            NavigationLink("Create or edit a destination field") { WorkspaceSettingsEditor(kind: .fields) }
                                .withCustomInstrumentationConfig(
                                    .useControlName("Create or edit a destination field"), .doNotReportStateVariable)
                        }
                        if session.mode == .live {
                            NavigationLink("Link a previous import") {
                                List {
                                    CRMCollection(path: "/imports") { previous in
                                        Button(previous["filename"].string) {
                                            MobileTelemetry.action("Select import")
                                            sourceImportID = previous["id"].string; duplicateMode = "update"
                                        }.withCustomInstrumentationConfig(.useControlName("Select import"), .doNotReportStateVariable)
                                    }
                                }.navigationTitle("Previous datasets")
                            }.withCustomInstrumentationConfig(.useControlName("Link a previous import"), .doNotReportStateVariable)
                            if !sourceImportID.isEmpty {
                                Button("Unlink previous import") {
                                    MobileTelemetry.action("Unlink previous import")
                                    sourceImportID = ""
                                }.withCustomInstrumentationConfig(.useControlName("Unlink previous import"), .doNotReportStateVariable)
                            }
                        }
                    }.onValueChange(of: dateOrder) { _ in applyMapping() }
                        .onValueChange(of: statusField) { _ in
                            statusMap = [:]; applyMapping()
                        }
                        .onValueChange(of: statusMap) { _ in applyMapping() }
                        .onValueChange(of: sourceImportID) { _ in applyMapping() }
                    Section("Column mapping") {
                        if table.indices.contains(header) {
                            ForEach(table[header].indices, id: \.self) { index in
                                Picker(table[header][index].isEmpty ? "Column \(index + 1)" : table[header][index], selection: Binding(
                                    get: { mapping[index] ?? "" },
                                    set: { mapping[index] = $0; setup.newFields[index] = nil; applyMapping() }
                                ).trackingSelection("Map import column")) {
                                    Text("Skip").tag("")
                                    ForEach(availableColumns, id: \.self) { Text(columnLabel($0)).tag($0) }
                                }.withCustomInstrumentationConfig(.useControlName("Map import column"), .doNotReportStateVariable)
                                if session.mode == .live {
                                    ImportColumnOptions(header: table[header][index], index: index, unmapped: (mapping[index] ?? "").isEmpty,
                                                        admin: session.isAdmin, setup: $setup)
                                }
                            }
                        }
                        if let mappingError { Text(mappingError).font(.footnote).foregroundStyle(.secondary) }
                    }
                }
                if !rows.isEmpty {
                    if session.mode == .live {
                        Section {
                            Picker("Matching leads", selection: $duplicateMode.trackingSelection("Matching leads")) {
                                Text("Skip duplicates").tag("skip")
                                Text("Compare and update").tag("update")
                                Text("Keep separate").tag("keep")
                            }.withCustomInstrumentationConfig(.useControlName("Matching leads"), .doNotReportStateVariable)
                        }
                    }
                    Section("Preview") {
                        ForEach(rows.indices.prefix(5), id: \.self) { index in
                            LabeledContent(rows[index]["name"] ?? "Unnamed lead", value: rows[index]["source"] ?? "")
                        }
                        Button(busy ? "Working…" : "Validate rows") {
                            MobileTelemetry.action("Validate rows")
                            if setup.newFields.isEmpty { Task { await validate() } }
                            else { confirmSetup = true }
                        }.withCustomInstrumentationConfig(.useControlName("Validate rows"))
                            .confirmationDialog("Save fields before validation?", isPresented: $confirmSetup, titleVisibility: .visible) {
                                Button("Save fields and validate") {
                                    MobileTelemetry.action("Confirm import field setup")
                                    Task { await validate() }
                                }.withCustomInstrumentationConfig(.useControlName("Confirm import field setup"), .doNotReportStateVariable)
                            } message: {
                                Text("Matching fields will be reused. New text fields remain in this workspace even if you cancel the import.")
                            }
                    }
                }
                if demoPreview {
                    Section("Review") {
                        LabeledContent("Validated rows", value: String(rows.count))
                        LabeledContent("Imported", value: String(demoImported))
                        if demoImported < rows.count {
                            Button("Import enquiries") {
                                MobileTelemetry.action("Import enquiries")
                                confirmation = true
                            }.withCustomInstrumentationConfig(.useControlName("Import enquiries"))
                        }
                    }
                }
            }
            if let job {
                Section("Import review") {
                    if job.formatVersion == 3, job.status != "DetailsDeleted", session.mode == .live {
                        NavigationLink("Row results and retained details") {
                            ImportResultTools(job: job) { Task { await reload(job.id) } }
                        }.withCustomInstrumentationConfig(
                            .useControlName("Row results and retained details"), .doNotReportStateVariable)
                    }
                    LabeledContent("File", value: job.filename)
                    LabeledContent("Status", value: job.status)
                    LabeledContent("Imported", value: "\(job.imported) of \(job.total)")
                    if job.invalid > 0 { LabeledContent("Invalid rows", value: String(job.invalid)) }
                    if session.mode == .live, job.canReadErrors(uid: session.uid, scope: session.profile?.member?.scope) {
                        NavigationLink("Validation errors") {
                            ImportErrors(job: job).trackDestination("View import errors")
                        }.withCustomInstrumentationConfig(.useControlName("View import errors"), .doNotReportStateVariable)
                    }
                    if let pending = job.pending { LabeledContent("Awaiting review", value: String(pending)) }
                    if job.formatVersion == 3 {
                        NavigationLink("Review rows") {
                            ImportRows(job: job, changed: { self.job = $0 }).trackDestination("Open import review")
                        }.withCustomInstrumentationConfig(.useControlName("Review rows"), .doNotReportStateVariable)
                        if session.can("imports:write") {
                            if job.status == "Preparing" { Button("Prepare next group") {
                                MobileTelemetry.action("Prepare next group")
                                Task { await advance("plan", job) }
                            }.withCustomInstrumentationConfig(.useControlName("Prepare next group")) }
                            if job.status == "Preview", (job.reviewOffset ?? 0) < job.total {
                                Button("Approve matched rows") {
                                    MobileTelemetry.action("Approve matched rows")
                                    Task { await advance("review", job) }
                                }.withCustomInstrumentationConfig(.useControlName("Approve matched rows"))
                            }
                            if ["Preview", "Importing"].contains(job.status), (job.pending ?? 0) == 0, (job.reviewOffset ?? 0) >= job.total {
                                Button(job.status == "Importing" ? "Continue import" : "Import reviewed enquiries") {
                                    MobileTelemetry.action("Continue import")
                                    confirmation = true
                                }.withCustomInstrumentationConfig(.useControlName("Continue import"))
                            }
                            if job.status == "Blocked" { Button("Refresh matches") {
                                MobileTelemetry.action("Refresh matches")
                                Task { await advance("refresh", job) }
                            }.withCustomInstrumentationConfig(.useControlName("Refresh matches")) }
                        }
                    }
                    Button("Reload status") {
                        MobileTelemetry.action("Reload status")
                        Task { await reload(job.id) }
                    }.withCustomInstrumentationConfig(.useControlName("Reload status"))
                }
            }
            if let error { Text(error).foregroundStyle(.secondary) }
            if session.mode == .live {
                Section { Button {
                    MobileTelemetry.action("Import history")
                    showHistory = true
                } label: { Label("Import history", systemImage: "clock") }.withCustomInstrumentationConfig(.useControlName("Import history")) }
            }
        }
        .navigationTitle("Import leads").disabled(busy)
        .onAppear {
            if session.mode == .demo, filename.isEmpty {
                selectTable([["Client", "Company", "Mobile", "Source"], ["Nia Bell", "Foundry Press", "+1 202 555 0184", "Referral"], ["Ellis Yu", "Pearl Paper", "+1 202 555 0185", "Website"]], filename: "December enquiries.xlsx", sheet: "Enquiries")
            }
        }
        .fileImporter(isPresented: $chooseFile, allowedContentTypes: [.salesDroneWorkbook, .commaSeparatedText]) { result in
            if case .success(let url) = result {
                MobileTelemetry.action("Choose import spreadsheet")
                Task { await open(url) }
            }
            else if case .failure(let issue) = result, (issue as NSError).code != NSUserCancelledError { error = issue.localizedDescription }
        }
        .onValueChange(of: setup) { _ in applyMapping() }
        .onValueChange(of: header) { _ in remap() }
        .onValueChange(of: duplicateMode) { _ in fileKey = UUID(); job = nil }
        .confirmationDialog("Import reviewed enquiries?", isPresented: $confirmation) {
            Button("Import enquiries") {
                MobileTelemetry.action("Import enquiries")
                Task { if session.mode == .demo { await importDemo() } else if let job { await advance("commit", job) } }
            }.withCustomInstrumentationConfig(.useControlName("Import enquiries"))
            Button("Cancel", role: .cancel) {
                MobileTelemetry.action("Cancel")
            }.withCustomInstrumentationConfig(.useControlName("Cancel"))
        }
        .sheet(isPresented: $showHistory) {
            ImportHistory { entry in
                job = entry
                filename = ""
                rows = []
                table = []
                workbookBytes = nil
                sheets = []
                error = nil
                showHistory = false
            }
        }
    }

    private func open(_ url: URL) async {
        guard !busy else { return }
        busy = true; error = nil
        defer { busy = false }
        do {
            let imported = try await Task.detached(priority: .userInitiated) {
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize
                guard let size, size <= 4_000_000 else { throw WorkspaceIssue.message("Choose a spreadsheet smaller than 4 MB.") }
                let bytes = try Data(contentsOf: url)
                if url.pathExtension.lowercased() == "xlsx" {
                    let file = try ExcelWorkbook(data: bytes)
                    let values = try file.read(file.sheets[0])
                    return (
                        Optional(bytes), file.sheets, file.date1904, file.sheets[0].name, values,
                        try file.fieldKeys(for: file.sheets[0])
                    )
                }
                guard let csv = String(data: bytes, encoding: .utf8) else { throw WorkspaceIssue.message("Use UTF-8 encoding for CSV.") }
                return (nil, [], false, "CSV", try CSVInput.table(csv), [Int: String]())
            }.value
            (workbookBytes, sheets, date1904) = (imported.0, imported.1, imported.2)
            fieldNotes = imported.5
            selectTable(imported.4, filename: url.lastPathComponent, sheet: imported.3)
        } catch { self.error = error.localizedDescription }
    }

    private func switchSheet(_ name: String) async {
        guard !busy, let bytes = workbookBytes, let sheet = sheets.first(where: { $0.name == name }) else { return }
        busy = true
        defer { busy = false }
        do {
            let (values, notes) = try await Task.detached(priority: .userInitiated) {
                let book = try ExcelWorkbook(data: bytes); return (try book.read(sheet), try book.fieldKeys(for: sheet))
            }.value
            fieldNotes = notes
            selectTable(values, filename: filename, sheet: name)
        } catch { self.error = error.localizedDescription }
    }

    private func selectTable(_ data: [[String]], filename: String, sheet: String) {
        table = data; self.filename = filename; currentSheet = sheet; header = 0
        job = nil; error = nil
        remap()
    }

    private func remap() {
        setup = ImportColumnSetup()
        mapping = table.indices.contains(header) ? CSVInput.defaultMapping(table[header]) : [:]
        if table.indices.contains(header) {
            for (i, title) in table[header].enumerated() {
                if header == 0, let key = fieldNotes[i], availableColumns.contains(key) {
                    mapping[i] = key
                } else if mapping[i] == nil {
                    mapping[i] = availableColumns.first { columnLabel($0).caseInsensitiveCompare(title) == .orderedSame }
                }
            }
        }
        if mapping.values.contains("leadId") { duplicateMode = "update" }
        applyMapping()
    }

    private func applyMapping() {
        fileKey = UUID(); job = nil; demoPreview = false; demoImported = 0
        do {
            rows = try CSVInput.map(table, header: header, mapping: mapping, date1904: date1904,
                                    included: setup.comments.union(setup.newFields.keys))
            mappingError = nil
        } catch { rows = []; mappingError = error.localizedDescription }
    }

    private func validate() async {
        guard !busy, !rows.isEmpty else { return }
        busy = true; error = nil
        defer { busy = false }
        do {
            if session.mode == .demo {
                for (index, row) in rows.enumerated() where (row["name"] ?? "").isEmpty || (row["phone"] ?? "").isEmpty {
                    throw WorkspaceIssue.message("Row \(index + 2) needs a name and phone number for the demo.")
                }
                demoPreview = true
            } else {
                struct Request: Encodable {
                    let filename: String; let rows: [MappedImportRow]; let sheet: String; var reviewed = true
                    let blankRows: Int
                    let duplicateMode, statusField, dateOrder: String; let statusMap: [String: String]; let sourceImportId: String?
                }
                guard let api = session.api else { throw WorkspaceIssue.offline }
                let columns = Set(mapping.filter { !$0.value.isEmpty }.keys).union(setup.newFields.keys).union(setup.comments)
                for row in table.dropFirst(header + 1) {
                    if columns.contains(where: { row.indices.contains($0) && (row[$0].hasPrefix("[FORMULA") || row[$0].hasPrefix("[LINK")) }) {
                        throw WorkspaceIssue.message("Replace formulas and links with literal values before importing.")
                    }
                }
                var mapped = rows
                if !setup.newFields.isEmpty {
                    guard session.isAdmin else { throw WorkspaceIssue.offline }
                    let current: CRMValue = try await api.request("/field-options")
                    let resolved = try setup.resolve(current, mapping: mapping, status: statusField)
                    mapped = try CSVInput.map(table, header: header, mapping: resolved.mapping, date1904: date1904, included: setup.comments)
                    if let patch = resolved.patch {
                        let _: CRMValue = try await api.request("/field-options", method: "PATCH", body: patch)
                        await rep.refresh()
                    }
                }
                let prepared = try mapped.map { fields -> MappedImportRow in
                    guard let source = Int(fields["sourceRow"] ?? ""), table.indices.contains(source - 1) else { throw RepIssue.badPage }
                    return MappedImportRow(fields: fields, comments: setup.notes(for: table[source - 1], headers: table[header]))
                }
                job = try await api.request(
                    "/imports/preview", method: "POST",
                    body: Request(
                        filename: filename, rows: prepared, sheet: currentSheet,
                        blankRows: table.count - header - 1 - prepared.count,
                        duplicateMode: duplicateMode, statusField: statusField, dateOrder: dateOrder, statusMap: statusMap,
                        sourceImportId: sourceImportID.nonempty), idempotencyKey: fileKey)
            }
        } catch { self.error = error.localizedDescription }
    }

    private func importDemo() async {
        guard !busy else { return }
        busy = true; error = nil
        defer { busy = false }
        do {
            for index in demoImported..<rows.count {
                let row = rows[index]
                let enquiry = row["enquiryDate"].flatMap { workspaceDate($0 + "T12:00:00Z") } ?? .now
                let draft = RepEnquiryDraft(name: row["name"] ?? "", company: row["company"] ?? "", phone: row["phone"] ?? "", email: row["email"] ?? "", source: row["source"] ?? "Referral", enquiryDate: enquiry, notes: row["initialDiscussion"] ?? "")
                try await rep.createEnquiry(draft, key: "\(fileKey.uuidString)-\(index)")
                demoImported = index + 1
            }
        } catch { self.error = error.localizedDescription }
    }

    private func reload(_ id: String) async {
        guard let api = session.api else { return }
        busy = true
        defer { busy = false }
        do { job = try await api.request("/imports/\(id)"); error = nil }
        catch { self.error = error.localizedDescription }
    }

    private func advance(_ action: String, _ job: ImportJobRecord) async {
        guard !busy, let api = session.api, let version = job.version else { return }
        busy = true; error = nil
        defer { busy = false }
        do {
            let operation = "\(job.id)-\(version)-\(action)"
            let key = actionKeys[operation] ?? UUID()
            actionKeys[operation] = key
            self.job = try await api.request("/imports/\(job.id)/\(action)", method: "POST", body: ["expectedVersion": version], idempotencyKey: key)
            actionKeys[operation] = nil
            if action == "commit" { await rep.refresh() }
        } catch { self.error = error.localizedDescription }
    }
}

enum CSVInput {
    static func label(_ key: String) -> String {
        [
            "leadId": "SalesDrone lead ID", "leadVersion": "SalesDrone version", "name": "Customer name", "company": "Company",
            "phone": "Phone number", "email": "Email", "source": "Enquiry source", "enquiryDate": "Enquiry date",
            "initialDiscussion": "Initial discussion",
        ][key] ?? LeadCriteria.label(key)
    }
    static let fields = [
        "name", "company", "phone", "countryCode", "email", "source", "enquiryDate", "initialDiscussion", "serial", "jobTitle", "website", "location",
        "zone", "legacyStatus", "stage", "comments", "followUp1", "followUp2", "followUp3", "followUp4", "leadId", "leadVersion",
    ]
    private static let names = [
        "email (optional)": "email", "salesdrone lead id (optional)": "leadId", "country code": "countryCode",
        "city / location": "location", "sector": "zone", "zone / sector": "zone",
        "job title": "jobTitle", "website": "website", "sl no": "serial", "enq source": "source", "contact no.": "phone",
        "location, city": "location", "enq date": "enquiryDate", "status": "legacyStatus",
        "first follow-up": "followUp1", "second follow-up": "followUp2", "third follow-up": "followUp3", "fourth follow-up": "followUp4",
        "1st follow up": "followUp1", "2nd follow up": "followUp2", "3rd follow up": "followUp3", "4th follow up": "followUp4",
        "salesdrone lead id": "leadId", "salesdrone version": "leadVersion", "sales stage": "stage", "enquiry status": "legacyStatus",
        "name": "name", "client": "name", "customer name": "name", "company": "company", "company name": "company",
        "phone": "phone", "mobile": "phone", "phone number": "phone", "email": "email", "email address": "email",
        "source": "source", "enquiry source": "source", "enquiry date": "enquiryDate", "enquirydate": "enquiryDate", "initial discussion": "initialDiscussion"
    ]

    static func table(_ csv: String) throws -> [[String]] {
        // Parse quoted commas, line breaks, and doubled quotes before mapping fields.
        var table: [[String]] = [], line: [String] = [], field = "", open = false, closed = false
        let text = csv.trimmingPrefix("\u{feff}").replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        var index = text.startIndex
        while index < text.endIndex {
            let char = text[index]
            index = text.index(after: index)
            if open {
                if char == "\"" {
                    if index < text.endIndex, text[index] == "\"" { field.append("\""); index = text.index(after: index) }
                    else { open = false; closed = true }
                } else { field.append(char) }
            } else if char == "," || char == "\n" {
                line.append(field); field = ""; closed = false
                if char == "\n" {
                    table.append(line); line = []
                    guard table.count <= 5001 else { throw WorkspaceIssue.message("Choose up to 5,000 rows per import.") }
                }
            } else if char == "\"", field.isEmpty, !closed { open = true }
            else if closed || char == "\"" { throw WorkspaceIssue.message("The CSV has a misplaced quotation mark.") }
            else { field.append(char) }
        }
        guard !open else { throw WorkspaceIssue.message("The CSV contains an unclosed quotation mark.") }
        if !line.isEmpty || !field.isEmpty || closed { line.append(field); table.append(line) }
        guard !table.isEmpty, table.count <= 5001, table.allSatisfy({ $0.count <= 250 }) else { throw WorkbookError.oversized }
        return table
    }

    static func defaultMapping(_ header: [String]) -> [Int: String] {
        var result: [Int: String] = [:]
        for (index, label) in header.enumerated() {
            if let key = names[label.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()] { result[index] = key }
        }
        return result
    }

    static func map(_ table: [[String]], header: Int, mapping: [Int: String], date1904: Bool, included: Set<Int> = []) throws -> [[String: String]] {
        guard table.indices.contains(header) else { throw WorkspaceIssue.message("Choose a worksheet with data.") }
        let mapped = mapping.filter { !$0.value.isEmpty }
        guard mapped.values.contains("phone") || mapped.values.contains("email") || mapped.values.contains("leadId") else {
            throw WorkspaceIssue.message("Map a phone number or email column to continue.")
        }
        guard Set(mapped.values).count == mapped.count else { throw WorkspaceIssue.message("Map each destination field only once.") }
        var result: [[String: String]] = []
        for (index, line) in table.enumerated() where index > header {
            var row: [String: String] = [:]
            for (column, key) in mapped where line.indices.contains(column) {
                var value = line[column].trimmingCharacters(in: .whitespacesAndNewlines)
                if key == "enquiryDate", let serial = Double(value), serial >= 1, serial < 2_958_466 {
                    guard date1904 || Int(serial) != 60 else { throw WorkspaceIssue.message("Row \(index + 1) has the invalid Excel date 29 February 1900.") }
                    let epoch = date1904 ? -2_082_844_800.0 : (serial < 60 ? -2_209_075_200.0 : -2_209_161_600.0)
                    let date = Date(timeIntervalSince1970: epoch + serial.rounded(.down) * 86_400)
                    value = String(date.ISO8601Format().prefix(10))
                }
                row[key] = value
            }
            guard row.values.contains(where: { !$0.isEmpty }) || included.contains(where: {
                line.indices.contains($0) && !line[$0].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }) else { continue }
            row["sourceRow"] = String(index + 1)
            result.append(row)
        }
        guard !result.isEmpty else { throw WorkspaceIssue.message("Choose a header with enquiry rows beneath it.") }
        return result
    }
}
