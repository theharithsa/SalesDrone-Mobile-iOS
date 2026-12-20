import Dynatrace
import SwiftUI

enum LeadSection: String, CaseIterable {
    case details = "Details and qualification"
    case activity = "Conversation"
    case journey = "Lead journey"

    static func order(_ saved: [String]?) -> [Self] {
        let sections = (saved ?? []).compactMap(Self.init(rawValue:))
        return sections.count == allCases.count && Set(sections) == Set(allCases) ? sections : allCases
    }
}

struct LeadLayout: View {
    @EnvironmentObject private var session: AppSession
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(session.leadSectionOrder, id: \.self) { section in
                        Text(section.rawValue)
                    }.onMove { from, to in
                        MobileTelemetry.action("Reorder lead sections")
                        var order = session.leadSectionOrder
                        order.move(fromOffsets: from, toOffset: to)
                        session.leadSectionOrder = order
                    }
                } footer: {
                    Text("Drag to reorder sections for your account on this iPhone. Contact details stay at the top.")
                }
                Button("Restore default order") {
                    MobileTelemetry.action("Reset lead layout")
                    session.leadSectionOrder = LeadSection.allCases
                }.withCustomInstrumentationConfig(.useControlName("Reset lead layout"), .doNotReportStateVariable)
            }.environment(\.editMode, .constant(.active))
                .navigationTitle("Lead layout")
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") {
                            MobileTelemetry.action("Close lead layout")
                            dismiss()
                        }.withCustomInstrumentationConfig(.useControlName("Close lead layout"), .doNotReportStateVariable)
                    }
                }
        }
    }
}
