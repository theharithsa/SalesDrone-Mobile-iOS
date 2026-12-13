import Dynatrace
import SwiftUI
import UniformTypeIdentifiers

struct ImportValidationError: Codable {
    let index: Int
    let error: String

    static func all(fetch: (String?) async throws -> RepPage<Self>) async throws -> [Self] {
        var errors: [Self] = []
        var cursor: String?
        var seen = Set<String>()
        repeat {
            try Task.checkCancellation()
            let page = try await fetch(cursor)
            errors += page.items
            guard errors.count <= 5000 else { throw RepIssue.badPage }
            // Cursors refer to chunks. A chunk with no invalid rows can have a successor.
            cursor = page.nextCursor
            if let cursor, !seen.insert(cursor).inserted { throw RepIssue.badPage }
        } while cursor != nil
        return errors
    }
}

struct ImportErrors: View {
    let job: ImportJobRecord
    @EnvironmentObject private var session: AppSession
    @State private var exporting = false
    @State private var error: String?
    @State private var document: ReportDocument?

    var body: some View {
        WorkspaceLoad(load: {
            guard let api = session.api, job.canReadErrors(uid: session.uid, scope: session.profile?.member?.scope) else {
                throw WorkspaceIssue.offline
            }
            return try await ImportValidationError.all { cursor in
                var query = [URLQueryItem(name: "limit", value: "100")]
                if let cursor { query.append(.init(name: "cursor", value: cursor)) }
                return try await api.request("/imports/" + job.id + "/errors", query: query)
            }
        }) { rows in
            List {
                Section(job.filename) {
                    LabeledContent("Errors", value: String(rows.count))
                    Button("Export error report") {
                        MobileTelemetry.action("Export import errors")
                        do {
                            let encoder = JSONEncoder()
                            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                            document = try ReportDocument(encoder.encode(rows))
                            exporting = true
                        } catch { self.error = error.localizedDescription }
                    }.withCustomInstrumentationConfig(.useControlName("Export import errors"), .doNotReportStateVariable)
                        .disabled(rows.isEmpty)
                }
                ForEach(rows, id: \.index) { row in
                    VStack(alignment: .leading) {
                        Text("Data row \(row.index + 1)").font(.headline)
                        Text(row.error).textSelection(.enabled)
                    }
                }
            }
        }.navigationTitle("Validation errors")
            .fileExporter(
                isPresented: $exporting, document: document, contentType: .json, defaultFilename: "SalesDrone import errors"
            ) {
                if case .failure(let issue) = $0 { error = issue.localizedDescription }
                document = nil
            }.repError($error)
    }
}
