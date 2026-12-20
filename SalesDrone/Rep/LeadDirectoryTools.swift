import Dynatrace
import SwiftUI

struct LeadCondition: Codable, Equatable {
    var field = "name"
    var op = "contains"
    var value = ""

    static func queryItem(_ conditions: [Self]) throws -> URLQueryItem {
        // Keep equivalent filters identical across screen updates, including the cache key.
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return .init(name: "filters", value: String(decoding: try encoder.encode(conditions), as: UTF8.self))
    }
}

struct LeadCriteria: Equatable {
    static let optionalFields: [String: WritableKeyPath<RepLead, String?>] = [
        "location": \.location, "zone": \.zone, "enquiryDate": \.enquiryDate, "initialDiscussion": \.initialDiscussion,
        "serial": \.serial, "legacyStatus": \.legacyStatus, "followUp1": \.followUp1, "followUp2": \.followUp2,
        "followUp3": \.followUp3, "followUp4": \.followUp4, "comments": \.comments, "latestComment": \.latestComment,
        "lastCallOutcome": \.lastCallOutcome, "lastContactAt": \.lastContactAt, "jobTitle": \.jobTitle, "website": \.website,
    ]
    static let columns = [
        "name", "company", "phone", "email", "stage", "source", "location", "zone", "enquiryDate", "legacyStatus", "initialDiscussion",
        "followUp1", "followUp2", "followUp3", "followUp4", "comments", "latestComment", "assignedToUid", "lastCallOutcome",
        "lastContactAt", "serial", "doNotContact", "needsReview",
    ]
    static func label(_ key: String) -> String {
        let labels = [
            "stage": "Sales stage", "assignedToUid": "Assigned to", "enquiryDate": "Enquiry date",
            "initialDiscussion": "Initial discussion", "lastContactAt": "Last contact", "doNotContact": "Do not contact",
            "needsReview": "Needs review",
        ]
        return labels[key] ?? key.replacingOccurrences(of: "([a-z])([A-Z0-9])", with: "$1 $2", options: .regularExpression).capitalized
    }
    var term = "", searchField = "all", source = "", owner = ""
    var conditions: [LeadCondition] = []
    var active: Bool { !term.isEmpty || !source.isEmpty || !owner.isEmpty || !conditions.isEmpty }
    static func values(_ lead: RepLead, _ key: String) -> [String] {
        if let path = optionalFields[key] { return [lead[keyPath: path] ?? ""] }
        if case .selections(let values) = lead.customFields[key] { return values }
        switch key {
        case "name": return [lead.name]
        case "company": return [lead.company]
        case "phone": return [lead.phone.isEmpty ? lead.originalPhone ?? "" : lead.phone]
        case "email": return [lead.email]
        case "stage": return [lead.stage]
        case "source": return [lead.source]
        case "assignedToUid": return [lead.assignedToUid ?? ""]
        case "doNotContact": return [String(lead.doNotContact)]
        case "needsReview": return [String(lead.needsReview)]
        default: return [lead.customFields[key]?.display ?? ""]
        }
    }
    func matches(_ record: RepLead) -> Bool {
        func norm(_ value: String) -> String {
            value.precomposedStringWithCompatibilityMapping.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        }
        if !term.isEmpty
            && !(searchField == "all" ? ["name", "company", "email", "phone", "location", "zone", "source", "latestComment", "comments", "initialDiscussion"] + Array(record.customFields.keys) : [searchField]).flatMap({
                Self.values(record, $0)
            }).contains(where: { norm($0).contains(norm(term)) })
        {
            return false
        }
        if !source.isEmpty && norm(source) != norm(record.source) { return false }
        if !owner.isEmpty && (owner == "__unassigned__" ? record.assignedToUid != nil : owner != record.assignedToUid) { return false }
        return conditions.allSatisfy { test in
            let values = Self.values(record, test.field)
            if test.op == "empty" { return values.allSatisfy { norm($0).isEmpty } }
            if test.op == "notEmpty" { return values.contains { !norm($0).isEmpty } }
            return values.contains { item in
                let a = norm(item)
                let b = norm(test.value)
                switch test.op {
                case "equals": return a == b
                case "exact": return test.field == "company" ? a == b : item == test.value
                case "startsWith": return a.hasPrefix(b)
                case "before": return !a.isEmpty && String(a.prefix(10)) < b
                case "after": return !a.isEmpty && String(a.prefix(10)) > b
                default: return a.contains(b)
                }
            }
        }
    }
}

struct LeadConditionsForm: View {
    @Binding var applied: LeadCriteria
    @State private var draft: LeadCriteria
    @EnvironmentObject private var store: RepStore
    @EnvironmentObject private var session: AppSession
    @Environment(\.dismiss) private var dismiss
    var limit: Int
    init(applied: Binding<LeadCriteria>, limit: Int = 16) {
        _applied = applied
        _draft = State(initialValue: applied.wrappedValue)
        self.limit = limit
    }
    var body: some View {
        Form {
            Section("Search") {
                TextField("Search leads", text: $draft.term).trackInputFocus("Focus lead filter input")
                Picker("Search in", selection: $draft.searchField.trackingSelection("Search in")) {
                    ForEach(["all", "name", "company", "phone", "email", "zone", "location"], id: \.self) {
                        Text(LeadCriteria.label($0)).tag($0)
                    }
                }.withCustomInstrumentationConfig(.useControlName("Search in"), .doNotReportStateVariable)
                Picker("Source", selection: $draft.source.trackingSelection("Source")) {
                    Text("All sources").tag("")
                    ForEach(store.fields["source"] ?? [], id: \.self) { Text($0).tag($0) }
                }.withCustomInstrumentationConfig(.useControlName("Source"), .doNotReportStateVariable)
                if session.isAdmin {
                    AssigneePicker(selected: $draft.owner, empty: "All owners")
                    Toggle(
                        "Unassigned only",
                        isOn: Binding(get: { draft.owner == "__unassigned__" }, set: { draft.owner = $0 ? "__unassigned__" : "" })
                            .trackingSelection("Unassigned only")
                    ).withCustomInstrumentationConfig(.useControlName("Unassigned only"), .doNotReportStateVariable)
                }
            }
            Section("Match all conditions") {
                ForEach(draft.conditions.indices, id: \.self) { index in
                    if index < draft.conditions.count {
                        condition(at: index)
                        Button("Remove condition", role: .destructive) {
                            MobileTelemetry.action("Remove condition")
                            draft.conditions.remove(at: index)
                        }.withCustomInstrumentationConfig(.useControlName("Remove condition"), .doNotReportStateVariable)
                    }
                }
                Button("Add condition") {
                    MobileTelemetry.action("Add condition")
                    draft.conditions.append(.init())
                }.withCustomInstrumentationConfig(.useControlName("Add condition"), .doNotReportStateVariable).disabled(
                    draft.conditions.count >= limit)
            }
        }.navigationTitle("Advanced filters")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        MobileTelemetry.action("Cancel")
                        dismiss()
                    }.withCustomInstrumentationConfig(.useControlName("Cancel"), .doNotReportStateVariable)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") {
                        MobileTelemetry.action("Apply")
                        applied = draft
                        dismiss()
                    }.withCustomInstrumentationConfig(.useControlName("Apply"), .doNotReportStateVariable)
                        .disabled(
                            draft.conditions.contains {
                                !["empty", "notEmpty"].contains($0.op)
                                    && $0.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            })
                }
            }
    }
    @ViewBuilder private func condition(at i: Int) -> some View {
        let filter = draft.conditions[i]
        let custom = store.fieldConfig?.customFields?.filter { !$0.deleted } ?? []
        Picker("Column", selection: $draft.conditions[i].field.trackingSelection("Column")) {
            ForEach(LeadCriteria.columns.filter { store.fieldConfig?.hiddenFields?.contains($0) != true }, id: \.self) {
                Text(store.fieldConfig?.labels?[$0] ?? LeadCriteria.label($0)).tag($0)
            }
            ForEach(custom) { Text($0.label).tag($0.id) }
        }.onValueChange(of: filter.field) { _ in
            guard draft.conditions.indices.contains(i) else { return }
            draft.conditions[i].op = "contains"
            draft.conditions[i].value = ""
        }.withCustomInstrumentationConfig(
            .useControlName("Column"), .doNotReportStateVariable)
        Picker("Comparison", selection: $draft.conditions[i].op.trackingSelection("Comparison")) {
            ForEach(["contains", "equals", "startsWith", "empty", "notEmpty"], id: \.self) { Text(LeadCriteria.label($0)).tag($0) }
            if ["stage", "source", "company"].contains(filter.field)
                || custom.contains(where: { $0.id == filter.field && ["select", "multiSelect"].contains($0.type) })
            {
                Text("Exact match").tag("exact")
            }
            if ["enquiryDate", "lastContactAt"].contains(filter.field)
                || custom.contains(where: { $0.id == filter.field && $0.type == "date" })
            {
                Text("Before").tag("before")
                Text("After").tag("after")
            }
        }.withCustomInstrumentationConfig(.useControlName("Comparison"), .doNotReportStateVariable)
        if filter.op == "exact", let field = custom.first(where: { $0.id == filter.field && !$0.options.isEmpty }) {
            Picker("Value", selection: $draft.conditions[i].value.trackingSelection("Select filter choice")) {
                Text("Choose").tag("")
                ForEach(field.options, id: \.self) { Text($0).tag($0) }
                if !filter.value.isEmpty && !field.options.contains(filter.value) {
                    Text(filter.value).tag(filter.value)
                }
            }.withCustomInstrumentationConfig(.useControlName("Select filter choice"), .doNotReportStateVariable)
        } else if !["empty", "notEmpty"].contains(filter.op) {
            TextField(["before", "after"].contains(filter.op) ? "YYYY-MM-DD" : "Value", text: $draft.conditions[i].value)
                .trackInputFocus("Focus lead filter input")
        }
    }
}

struct FilteredLeadsScreen: View {
    let field: String, value: String, title: String
    @State private var revision = 0
    @EnvironmentObject private var store: RepStore
    var body: some View {
        let filter = LeadCondition(field: field, op: value.isEmpty ? "empty" : (field == "company" ? "exact" : "equals"), value: value)
        List {
            CRMCollection(
                path: "/leads",
                query: [(try? LeadCondition.queryItem([filter])) ?? .init(name: "filters", value: "[]")],
                revision: revision,
                empty: "No matching leads",
                demo: store.leads.filter { LeadCriteria(conditions: [filter]).matches($0) }.map {
                    .object(["id": .text($0.id), "name": .text($0.name), "company": .text($0.company)])
                }
            ) { lead in
                NavigationLink(value: AppRoute.lead(lead["id"].string)) {
                    VStack(alignment: .leading) {
                        Text(lead["name"].string)
                        Text(lead["company"].string).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }.navigationTitle(title)
            .refreshable {
                MobileTelemetry.action("Refresh grouped leads")
                store.api?.invalidateReads()
                revision += 1
            }
    }
}

struct CompaniesScreen: View {
    @EnvironmentObject private var store: RepStore
    @EnvironmentObject private var session: AppSession
    @State private var search = ""
    @State private var company: String?
    @State private var revision = 0
    var body: some View {
        let names = Set(store.leads.map(\.company).filter { !$0.isEmpty && $0.lowercased().hasPrefix(search.lowercased()) }).sorted()
        List {
            CRMCollection(
                path: "/companies", query: search.isEmpty ? [] : [.init(name: "search", value: search)],
                revision: revision, empty: "No companies match",
                demo: names.map { .object(["name": .text($0)]) }
            ) { row in
                let name = row["name"].string
                NavigationLink(value: AppRoute.filteredLeads(field: "company", value: name, title: name)) {
                    Label(name, systemImage: "building.2")
                }
                .swipeActions {
                    if session.can("leads:create") {
                        Button("Add enquiry") {
                            MobileTelemetry.action("Add enquiry")
                            company = name
                        }.withCustomInstrumentationConfig(.useControlName("Add enquiry"), .doNotReportStateVariable)
                    }
                }
                .contextMenu {
                    if session.can("leads:create") {
                        Button("Add enquiry") {
                            MobileTelemetry.action("Add enquiry")
                            company = name
                        }.withCustomInstrumentationConfig(.useControlName("Add enquiry"), .doNotReportStateVariable)
                    }
                }
            }
        }.searchable(text: $search, prompt: "Company name").navigationTitle("Companies")
            .refreshable {
                MobileTelemetry.action("Refresh companies")
                store.api?.invalidateReads()
                revision += 1
            }
            .sheet(isPresented: Binding(get: { company != nil }, set: { if !$0 { company = nil } })) {
                NavigationStack { EnquiryForm(company: company ?? "") }
            }
    }
}
