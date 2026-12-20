import Dynatrace
import SwiftUI

struct ImportHistory: View {
    let choose: (ImportJobRecord) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.timeZone) private var zone
    @State private var status = ""
    @State private var from = Date.now
    @State private var to = Date.now
    @State private var useFrom = false
    @State private var useTo = false
    @State private var revision = 0

    private var invalidDates: Bool {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return useFrom && useTo && calendar.startOfDay(for: from) > calendar.startOfDay(for: to)
    }

    private var query: [URLQueryItem] {
        var options: [URLQueryItem] = []
        let format = ISO8601DateFormatter()
        format.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        if !status.isEmpty { options.append(.init(name: "status", value: status)) }
        if useFrom { options.append(.init(name: "from", value: format.string(from: calendar.startOfDay(for: from)))) }
        if useTo, let end = calendar.dateInterval(of: .day, for: to)?.end {
            options.append(.init(name: "to", value: format.string(from: end.addingTimeInterval(-0.001))))
        }
        return options
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Status", selection: $status.trackingSelection("Filter import history status")) {
                        Text("All statuses").tag("")
                        ForEach(
                            ["Preparing", "Preview", "Importing", "Blocked", "Completed", "Deleting", "DetailsDeleted"], id: \.self
                        ) {
                            Text(LeadCriteria.label($0)).tag($0)
                        }
                    }.withCustomInstrumentationConfig(.useControlName("Filter import history status"), .doNotReportStateVariable)
                    Toggle("Start date", isOn: $useFrom.trackingSelection("Enable import start date"))
                        .withCustomInstrumentationConfig(.useControlName("Enable import start date"), .doNotReportStateVariable)
                    if useFrom {
                        DatePicker("From", selection: $from.trackingSelection("Set import start date"), displayedComponents: .date)
                            .withCustomInstrumentationConfig(.useControlName("Set import start date"), .doNotReportStateVariable)
                    }
                    Toggle("End date", isOn: $useTo.trackingSelection("Enable import end date"))
                        .withCustomInstrumentationConfig(.useControlName("Enable import end date"), .doNotReportStateVariable)
                    if useTo {
                        DatePicker("Through", selection: $to.trackingSelection("Set import end date"), displayedComponents: .date)
                            .withCustomInstrumentationConfig(.useControlName("Set import end date"), .doNotReportStateVariable)
                    }
                }
                if invalidDates {
                    Text("Choose an end date on or after the start date.")
                } else {
                    WorkspacePages(path: "/imports", revision: revision, empty: "No matching imports.", query: query) {
                        (entry: ImportJobRecord) in
                        Button {
                            MobileTelemetry.action("Open import history item")
                            choose(entry)
                        } label: {
                            LabeledContent(entry.filename, value: entry.status)
                        }.withCustomInstrumentationConfig(.useControlName("Open import history item"))
                    }.id(query)
                }
            }.navigationTitle("Import history")
                .refreshable {
                    MobileTelemetry.action("Refresh import history")
                    revision += 1
                }
                .toolbar {
                    Button("Done") {
                        MobileTelemetry.action("Close import history")
                        dismiss()
                    }.withCustomInstrumentationConfig(.useControlName("Close import history"), .doNotReportStateVariable)
                }
        }
    }
}
