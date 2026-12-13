import Dynatrace
import SwiftUI
import UniformTypeIdentifiers

struct ImportColumnSetup: Equatable {
    var comments = Set<Int>()
    var newFields: [Int: String] = [:]

    struct Comment: Codable {
        let sourceColumn: String
        let sourceIndex: Int
        let notes: String
    }

    func notes(for row: [String], headers: [String]) -> [Comment] {
        comments.sorted().compactMap { i in
            guard row.indices.contains(i), headers.indices.contains(i) else { return nil }
            let note = row[i].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !note.isEmpty else { return nil }
            let name = headers[i].trimmingCharacters(in: .whitespacesAndNewlines)
            return Comment(sourceColumn: name.isEmpty ? "Column \(i + 1)" : String(name.prefix(100)), sourceIndex: i, notes: note)
        }
    }

    func resolve(_ config: CRMValue, mapping: [Int: String], status: String) throws -> (mapping: [Int: String], patch: CRMValue?) {
        func key(_ input: String) -> String {
            input.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCompatibilityMapping.lowercased()
        }
        var reserved = Set(config["labels"].fields.values.map { key($0.string) })
        reserved.formUnion(CSVInput.fields.map { key(CSVInput.label($0)) })
        var fields = config["customFields"].entries
        var result = mapping
        for i in newFields.keys.sorted() {
            let label = (newFields[i] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !label.isEmpty, label.utf16.count <= 80,
                !label.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains),
                reserved.insert(key(label)).inserted
            else {
                throw WorkspaceIssue.message("Choose a distinct name of up to 80 characters for column \(i + 1).")
            }
            let id: String
            if let field = fields.first(where: { !$0["deleted"].enabled && key($0["label"].string) == key(label) }) {
                id = field["id"].string
            } else {
                id = "cf_" + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
                fields.append(
                    .object([
                        "id": .text(id), "label": .text(label), "type": .text("text"), "required": .bool(false),
                        "deleted": .bool(false), "options": .list([]),
                    ]))
            }
            guard id != status, !result.contains(where: { $0.key != i && $0.value == id }) else {
                throw WorkspaceIssue.message("Another column already uses this field.")
            }
            result[i] = id
        }
        guard fields.count <= 100, fields.filter({ !$0["deleted"].enabled }).count <= 30 else {
            throw WorkspaceIssue.message("Choose fewer fields. This workspace supports 30 active custom fields.")
        }
        guard fields.count > config["customFields"].entries.count else { return (result, nil) }
        return (result, .object(["expectedVersion": config["version"], "values": config["values"], "customFields": .list(fields)]))
    }

    static let template =
        "Enquiry source,Customer name,Phone number,Company name,City / location,Sector,Enquiry date,Enquiry status,Email (optional),Country code,Sales stage,Job title,Website,SalesDrone lead ID (optional),SalesDrone version,Initial discussion,First follow-up,Second follow-up,Third follow-up,Fourth follow-up\n"
}

struct ImportColumnOptions: View {
    let header: String
    let index: Int
    let unmapped: Bool
    let admin: Bool
    @Binding var setup: ImportColumnSetup

    var body: some View {
        let name = header.isEmpty ? "Column \(index + 1)" : header
        if index < 40 {
            Toggle(
                "Import as comment",
                isOn: Binding(
                    get: { setup.comments.contains(index) },
                    set: { on in
                        if on { setup.comments.insert(index) } else { setup.comments.remove(index) }
                    }
                ).trackingSelection("Import column as comment")
            )
            .accessibilityLabel("Import \(name) as comment")
            .withCustomInstrumentationConfig(.useControlName("Import column as comment"), .doNotReportStateVariable)
        }
        if unmapped && admin {
            Toggle(
                "Create or reuse field",
                isOn: Binding(
                    get: { setup.newFields[index] != nil },
                    set: { setup.newFields[index] = $0 ? String(name.prefix(80)) : nil }
                ).trackingSelection("Create field for import")
            )
            .accessibilityLabel("Create field for \(name)")
            .withCustomInstrumentationConfig(.useControlName("Create field for import"), .doNotReportStateVariable)
            if setup.newFields[index] != nil {
                TextField(
                    "Field name",
                    text: Binding(
                        get: { setup.newFields[index] ?? "" }, set: { setup.newFields[index] = $0 }
                    )
                ).trackInputFocus("Name import field")
            }
        }
    }
}

struct ImportTemplate: View {
    @State private var exporting = false
    @State private var error: String?
    var body: some View {
        Button("Get CSV template") {
            MobileTelemetry.action("Download import template")
            exporting = true
        }.withCustomInstrumentationConfig(.useControlName("Download import template"), .doNotReportStateVariable)
            .fileExporter(
                isPresented: $exporting, document: ReportDocument(Data(ImportColumnSetup.template.utf8)),
                contentType: .commaSeparatedText, defaultFilename: "SalesDrone-enquiry-template"
            ) { result in
                if case .failure(let issue) = result { error = issue.localizedDescription }
            }.repError($error)
    }
}
