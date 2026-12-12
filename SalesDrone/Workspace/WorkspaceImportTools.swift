import Dynatrace
import SwiftUI
import UniformTypeIdentifiers

struct ImportResultTools: View {
    let job: ImportJobRecord, changed: () -> Void
    @EnvironmentObject private var session: AppSession
    @Environment(\.dismiss) private var dismiss
    @State private var report: ReportDocument?
    @State private var exporting = false
    @State private var busy = false
    @State private var confirmation = ""
    @State private var error: String?
    var body: some View {
        Form {
            Section(job.filename) {
                Button("Export row results") {
                    MobileTelemetry.action("Export row results")
                    Task { await export() }
                }.withCustomInstrumentationConfig(.useControlName("Export row results"), .doNotReportStateVariable).disabled(busy)
                if let error { Text(error) }
            }
            if session.isAdmin, let version = job.version {
                Section("Delete retained details") {
                    Text(
                        "This stops unfinished import work and deletes its retained rows and comparison values. Leads already saved keep their history."
                    )
                    TextField("Type DELETE IMPORT DETAILS", text: $confirmation).trackInputFocus("Focus import result input")
                        .autocorrectionDisabled().textInputAutocapitalization(.characters)
                    CRMAction(
                        "Delete import details", path: "/imports/" + job.id, method: "DELETE",
                        payload: .object(["expectedVersion": .integer(version), "confirmation": .text(confirmation)]), confirms: true
                    ) { _ in
                        changed()
                        dismiss()
                    }.disabled(confirmation != "DELETE IMPORT DETAILS")
                }
            }
        }.navigationTitle("Import results")
            .fileExporter(isPresented: $exporting, document: report, contentType: .json, defaultFilename: "SalesDrone import results") {
                result in
                if case .failure(let issue) = result { error = issue.localizedDescription }
                report = nil
            }
    }
    private func export() async {
        guard !busy, let api = session.api else { return }
        busy = true
        error = nil
        defer { busy = false }
        do {
            var rows: [CRMValue] = []
            var cursor: String?
            var seen = Set<String>()
            repeat {
                let page: RepPage<CRMValue> = try await api.request(
                    "/imports/" + job.id + "/report", query: cursor.map { [.init(name: "cursor", value: $0)] } ?? [])
                rows += page.items
                guard rows.count <= 5000 else { throw WorkspaceIssue.message("The import exceeds the row report limit.") }
                cursor = page.nextCursor
                if let cursor, !seen.insert(cursor).inserted { throw RepIssue.badPage }
            } while cursor != nil
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            report = try ReportDocument(encoder.encode(rows))
            exporting = true
        } catch { self.error = error.localizedDescription }
    }
}
