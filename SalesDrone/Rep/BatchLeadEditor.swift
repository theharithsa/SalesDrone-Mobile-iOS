import Dynatrace
import SwiftUI

struct BatchLeadEditor: View {
    let leads: [RepLead]
    @EnvironmentObject private var store: RepStore
    @EnvironmentObject private var session: AppSession
    @State private var selected = Set<String>()
    @State private var field = "stage"
    @State private var value = ""
    @State private var owner = ""
    @State private var reassign = false
    @State private var busy = false
    @State private var customValues: [String: RepFieldValue] = [:]
    @State private var staged: [String: CRMValue] = [:]
    @State private var clearing = false
    @State private var review: Review?
    @State private var message: String?
    private struct Review {
        let body, result: CRMValue
        let key = UUID()
    }
    private var custom: [RepCustomField] { store.fieldConfig?.customFields?.filter { !$0.deleted } ?? [] }
    private var choices: [String] {
        (["stage", "source", "company", "location", "zone", "jobTitle", "legacyStatus", "tags"].filter {
            store.fieldConfig?.hiddenFields?.contains($0) != true
        }) + custom.map(\.id)
    }
    var body: some View {
        List {
            if let review {
                Section("Review changes") {
                    Text("\(review.result["changedCount"].string) of \(review.result["count"].string) leads will change.")
                    ForEach(review.result["items"].entries, id: \.self) { row in
                        VStack(alignment: .leading) {
                            Text(row["name"].string)
                            ForEach(row["after"].fields.keys.sorted(), id: \.self) { key in
                                Text(LeadCriteria.label(key) + " · " + row["before"][key].string + " → " + row["after"][key].string)
                                    .font(.caption)
                            }
                        }
                    }
                    Button("Apply reviewed changes") {
                        MobileTelemetry.action("Apply reviewed changes")
                        Task { await apply(review) }
                    }.withCustomInstrumentationConfig(.useControlName("Apply reviewed changes"), .doNotReportStateVariable)
                    Button("Back to selection") {
                        MobileTelemetry.action("Back to selection")
                        self.review = nil
                    }.withCustomInstrumentationConfig(.useControlName("Back to selection"), .doNotReportStateVariable)
                }
            } else {
                Section("Select up to 25 leads") {
                    ForEach(leads) { lead in
                        Toggle(
                            store.displayName(for: lead),
                            isOn: Binding(
                                get: { selected.contains(lead.id) },
                                set: { on in
                                    if on { selected.insert(lead.id) } else { selected.remove(lead.id) }
                                }
                            ).trackingSelection("Change batch edit")
                        ).disabled(!selected.contains(lead.id) && selected.count >= 25).withCustomInstrumentationConfig(
                            .useControlName("Change batch edit"), .doNotReportStateVariable)
                    }
                }
                Section("Change") {
                    Picker("Field", selection: $field.trackingSelection("Field")) {
                        ForEach(choices, id: \.self) { key in
                            Text(custom.first { $0.id == key }?.label ?? LeadCriteria.label(key)).tag(key)
                        }
                    }.onValueChange(of: field) { _ in value = "" }.withCustomInstrumentationConfig(
                        .useControlName("Field"), .doNotReportStateVariable)
                    if let f = custom.first(where: { $0.id == field }) {
                        CustomLeadInput(field: f, values: $customValues)
                    } else if let options = store.fields[field], !options.isEmpty {
                        Picker("New value", selection: $value.trackingSelection("New value")) {
                            Text("Choose").tag("")
                            ForEach(options, id: \.self) { Text($0).tag($0) }
                        }.withCustomInstrumentationConfig(.useControlName("New value"), .doNotReportStateVariable)
                    } else {
                        TextField("New value", text: $value).trackInputFocus("Focus batch edit input")
                    }
                    Toggle("Clear this field", isOn: $clearing.trackingSelection("Clear batch field")).withCustomInstrumentationConfig(
                        .useControlName("Clear batch field"), .doNotReportStateVariable)
                    Button("Add field change") {
                        MobileTelemetry.action("Add batch field change")
                        do {
                            if let current = try proposedValue() {
                                staged[field] = current
                                value = ""
                                customValues[field] = nil
                                clearing = false
                            }
                        } catch { message = error.localizedDescription }
                    }.withCustomInstrumentationConfig(.useControlName("Add batch field change"))
                    ForEach(staged.keys.sorted(), id: \.self) { key in
                        HStack {
                            LabeledContent(
                                custom.first { $0.id == key }?.label ?? LeadCriteria.label(key),
                                value: staged[key] == .null ? "Clear" : staged[key]?.string ?? "")
                            Button {
                                MobileTelemetry.action("Remove batch field change")
                                staged.removeValue(forKey: key)
                            } label: {
                                Label("Remove change", systemImage: "minus.circle").labelStyle(.iconOnly)
                            }
                            .withCustomInstrumentationConfig(.useControlName("Remove batch field change"))
                        }
                    }
                    if session.can("assignments:write") {
                        Toggle("Change assignment", isOn: $reassign.trackingSelection("Change assignment"))
                            .withCustomInstrumentationConfig(.useControlName("Change assignment"), .doNotReportStateVariable)
                        if reassign { AssigneePicker(selected: $owner) }
                    }
                    Button("Preview changes") {
                        MobileTelemetry.action("Preview changes")
                        Task { await preview() }
                    }.withCustomInstrumentationConfig(.useControlName("Preview changes"), .doNotReportStateVariable).disabled(
                        selected.isEmpty || (value.isEmpty && customValues[field] == nil && !reassign && staged.isEmpty && !clearing))
                }
            }
            if let message { Text(message).foregroundStyle(.secondary) }
        }.disabled(busy).navigationTitle("Batch edit")
    }
    private func proposedValue() throws -> CRMValue? {
        if clearing { return field.hasPrefix("cf_") ? .null : field == "tags" ? .list([]) : .text("") }
        if let v = customValues[field] { return try JSONDecoder().decode(CRMValue.self, from: JSONEncoder().encode(v)) }
        guard !value.isEmpty else { return nil }
        if field == "tags" { return .list(value.split(separator: ",").map { .text($0.trimmingCharacters(in: .whitespaces)) }) }
        return .text(value)
    }
    private func preview() async {
        guard !busy, session.can("leads:edit"), !selected.isEmpty, selected.count <= 25 else { return }
        busy = true
        defer { busy = false }
        message = nil
        do {
            var fields = staged
            if let pending = try proposedValue() { fields[field] = pending }
            let custom = fields.filter { $0.key.hasPrefix("cf_") }
            var changes = fields.filter { !$0.key.hasPrefix("cf_") }
            if !custom.isEmpty { changes["customFields"] = .object(custom) }
            let items = leads.filter { selected.contains($0.id) }.map {
                CRMValue.object(["id": .text($0.id), "expectedVersion": .integer($0.version)])
            }
            var input: [String: CRMValue] = ["items": .list(items), "changes": .object(changes)]
            if reassign { input["assignedToUid"] = owner.isEmpty ? .null : .text(owner) }
            let body = CRMValue.object(input)
            let result: CRMValue
            if store.isDemo {
                result = try store.demoBatch(body, apply: false)
            } else if let api = session.api {
                result = try await api.request("/leads/batch/preview", method: "POST", body: body)
            } else {
                throw WorkspaceIssue.offline
            }
            review = Review(body: body, result: result)
        } catch { message = error.localizedDescription }
    }
    private func apply(_ review: Review) async {
        guard !busy, session.can("leads:edit") else { return }
        busy = true
        defer { busy = false }
        do {
            let result: CRMValue
            if store.isDemo {
                result = try store.demoBatch(review.body, apply: true)
            } else if let api = session.api {
                result = try await api.request("/leads/batch", method: "POST", body: review.body, idempotencyKey: review.key)
                await store.refresh()
            } else {
                throw WorkspaceIssue.offline
            }
            message = "\(result["changedCount"].string) leads updated."
            self.review = nil
            selected = []
            staged = [:]
            customValues = [:]
            value = ""
            clearing = false
        } catch { message = error.localizedDescription }
    }
}
