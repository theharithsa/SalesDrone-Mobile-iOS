import Dynatrace
import SwiftUI

/// Editable keys and scalar types are taken from the matching v1 PATCH schema.
enum WorkspaceSetting: String, CaseIterable {
    case mail = "Email preferences"
    case policy = "Workspace email policy"
    case beta = "Email Beta access"
    case scoring = "Lead scoring"
    case insights = "AI insights"
    case research = "Research and indexing"
    case fields = "Fields and layout"
    var path: String {
        switch self {
        case .mail: "/email/preferences"
        case .policy: "/email/settings"
        case .beta: "/email/beta/settings"
        case .scoring: "/scoring-settings"
        case .insights: "/ai-settings"
        case .research: "/lead-research-settings"
        case .fields: "/field-options"
        }
    }
    var keys: [String] {
        switch self {
        case .mail:
            [
                "leadUpdates", "taskUpdates", "releaseUpdates", "dailyEnabled", "dailyTime", "weeklyEnabled", "weeklyDay", "weeklyTime",
                "timezone", "digestInsights",
            ]
        case .policy: ["enabled", "events", "outcomeRecipientUid", "releaseAnnouncementsEnabled"]
        case .beta: ["enabled", "memberIds"]
        case .scoring: ["enabled", "factors"]
        case .insights: ["insightMode", "instructions"]
        case .research: ["convertedStages", "failedStages", "archiveReviewStages", "inactivityDays", "timezone", "indexingEnabled"]
        case .fields: ["labels", "values", "customFields", "hiddenFields", "fieldOrder", "headerFields"]
        }
    }
    var sample: CRMValue {
        var v: [String: CRMValue] = ["version": .integer(1)]
        switch self {
        case .mail:
            for k in ["leadUpdates", "taskUpdates", "releaseUpdates", "dailyEnabled", "weeklyEnabled", "digestInsights"] {
                v[k] = .bool(k != "digestInsights")
            }
            v["dailyTime"] = .text("09:00")
            v["weeklyTime"] = .text("09:00")
            v["weeklyDay"] = .integer(1)
            v["timezone"] = .text(TimeZone.current.identifier)
        case .policy:
            v["enabled"] = .bool(false)
            v["events"] = .object(["daily": .bool(true), "weekly": .bool(true)])
            v["outcomeRecipientUid"] = .null
            v["releaseAnnouncementsEnabled"] = .bool(false)
        case .beta:
            v["enabled"] = .bool(false)
            v["memberIds"] = .list([])
        case .scoring:
            v["enabled"] = .bool(true)
            v["factors"] = .list([])
        case .insights:
            v["insightMode"] = .text("manual")
            v["instructions"] = .text("")
        case .research:
            for k in ["convertedStages", "failedStages", "archiveReviewStages"] { v[k] = .list([]) }
            v["timezone"] = .text(TimeZone.current.identifier)
            v["indexingEnabled"] = .bool(false)
            v["inactivityDays"] = .null
        case .fields:
            v["labels"] = .object(["name": .text("Name"), "company": .text("Company")])
            v["values"] = .object(["stage": .list([.text("New"), .text("Working")])])
            for k in ["fieldOrder", "headerFields", "customFields", "hiddenFields"] { v[k] = .list([]) }
        }
        return .object(v)
    }
}

struct WorkspaceSettingsEditor: View {
    let kind: WorkspaceSetting
    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var store: RepStore
    @State private var revision = 0
    var body: some View {
        WorkspaceLoad(
            revision: revision,
            load: {
                if session.mode == .demo { return session.demoSettings[kind.path] ?? kind.sample }
                guard let api = session.api, kind == .mail || session.isAdmin else { throw WorkspaceIssue.offline }
                let current: CRMValue = try await api.request(kind.path)
                return current
            }
        ) { value in
            SettingsDraft(kind: kind, original: value, reload: { revision += 1 }) { payload in
                guard kind == .mail || session.isAdmin else { throw WorkspaceIssue.offline }
                if session.mode == .demo {
                    var saved = payload.fields
                    saved["version"] = .integer((Int(payload["expectedVersion"].string) ?? 1) + 1)
                    saved.removeValue(forKey: "expectedVersion")
                    session.demoSettings[kind.path] = .object(saved)
                } else {
                    guard let api = session.api else { throw WorkspaceIssue.offline }
                    let _: CRMValue = try await api.request(kind.path, method: "PATCH", body: payload)
                    if kind == .fields { await store.refresh() }
                }
                revision += 1
            }.id(value)
        }.navigationTitle(kind.rawValue)
    }
}

private struct SettingsDraft: View {
    let kind: WorkspaceSetting, original: CRMValue
    let reload: () -> Void
    let save: (CRMValue) async throws -> Void
    @State private var values: [String: CRMValue]
    @State private var busy = false
    @State private var feedback: String?
    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var rep: RepStore
    init(kind: WorkspaceSetting, original: CRMValue, reload: @escaping () -> Void, save: @escaping (CRMValue) async throws -> Void) {
        self.kind = kind
        self.original = original
        self.reload = reload
        self.save = save
        _values = State(initialValue: original.fields.filter { kind.keys.contains($0.key) })
    }
    var body: some View {
        let pending = kind == .fields && original["choiceRename"]["status"].string == "Pending"
        let dirty = values != original.fields.filter { kind.keys.contains($0.key) }
        Form {
            if kind == .fields && session.isAdmin && session.mode == .live {
                RenameChoiceSection(original: original, dirty: dirty, busy: $busy, reload: reload, save: save)
            }
            ForEach(kind.keys, id: \.self) { key in
                let binding = Binding<CRMValue>(get: { values[key] ?? .null }, set: { values[key] = $0 })
                if key == "memberIds" {
                    Section("Pilot members") {
                        CRMCollection(
                            path: "/members",
                            demo: [.object(["id": .text("demo"), "name": .text(session.displayName), "active": .bool(true)])]
                        ) { row in
                            if row["active"].enabled { multiChoice(row["name"].string, id: row["id"], binding) }
                        }
                    }
                } else if key == "outcomeRecipientUid" {
                    AssigneePicker(
                        title: "Outcome recipient",
                        selected: Binding(
                            get: { binding.wrappedValue.string }, set: { binding.wrappedValue = $0.isEmpty ? .null : .text($0) }))
                } else if ["convertedStages", "failedStages", "archiveReviewStages", "hiddenFields", "headerFields", "fieldOrder"]
                    .contains(key)
                {
                    choices(for: key, binding: binding)
                } else {
                    SettingsValueInput(key: key, value: binding)
                }
            }.disabled(pending)
            if kind == .research, session.mode == .live {
                Text("Enabling indexing processes workspace notes with the configured AI provider and may incur usage charges.")
                    .font(.footnote).foregroundStyle(.secondary)
                if session.can("assistant:query") {
                    NavigationLink("Knowledge index") { KnowledgeIndex().trackDestination("View index status") }
                        .withCustomInstrumentationConfig(.useControlName("View index status"), .doNotReportStateVariable)
                } else if original["indexingEnabled"].enabled && session.can("members:write") {
                    CRMAction("Rebuild knowledge index", path: "/lead-assistant/index", payload: .object([:]), confirms: true)
                }
            }
            if let feedback { Text(feedback) }
            Button("Save changes") {
                MobileTelemetry.action("Save changes")

                Task {
                    guard !busy else { return }
                    busy = true
                    defer { busy = false }
                    do {
                        var data = values
                        data["expectedVersion"] = original["version"]
                        try await save(.object(data))
                        feedback = "Changes saved."
                    } catch { feedback = error.localizedDescription }
                }
            }.withCustomInstrumentationConfig(.useControlName("Save changes"), .doNotReportStateVariable).disabled(
                busy || pending || !dirty)
        }.disabled(busy)
    }
    private func choices(for key: String, binding: Binding<CRMValue>) -> some View {
        let labels = original["labels"].fields
        let custom = values["customFields"]?.entries.filter { !$0["deleted"].enabled } ?? []
        let optional = Array(labels.keys.filter { $0 != "enquiryDate" }) + ["followUp1", "followUp2", "followUp3", "followUp4"]
        let eligible =
            key.hasSuffix("Stages")
            ? (rep.fields["stage"] ?? [])
            : key == "hiddenFields"
                ? optional : Array(labels.keys) + LeadCriteria.columns + ["createdAt"] + custom.map { $0["id"].string }
        let selected = binding.wrappedValue.entries
        func title(_ key: String) -> String {
            custom.first { $0["id"].string == key }?["label"].string ?? labels[key]?.string ?? LeadCriteria.label(key)
        }
        return DisclosureGroup(LeadCriteria.label(key)) {
            if key == "headerFields" || key == "fieldOrder" {
                ForEach(selected, id: \.self) { item in
                    Text(title(item.string))
                }
                .onMove { source, target in
                    MobileTelemetry.action("Reorder workspace fields")
                    var order = selected
                    order.move(fromOffsets: source, toOffset: target)
                    binding.wrappedValue = .list(order)
                }
            }
            ForEach(Array(Set(eligible)).sorted(), id: \.self) { value in
                multiChoice(title(value), id: .text(value), binding)
                    .disabled(key == "headerFields" && selected.count >= 6 && !selected.contains(.text(value)))
            }
        }.withCustomInstrumentationConfig(.useControlName("Choose workspace fields"), .doNotReportStateVariable)
            .toolbar { if key == "fieldOrder" { EditButton() } }
    }
    private func multiChoice(_ title: String, id: CRMValue, _ binding: Binding<CRMValue>) -> some View {
        Toggle(
            title,
            isOn: Binding(
                get: { binding.wrappedValue.entries.contains(id) },
                set: { on in
                    let old = binding.wrappedValue.entries.filter { $0 != id }
                    binding.wrappedValue = .list(on ? old + [id] : old)
                }
            ).trackingSelection("Change workspace settings")
        ).withCustomInstrumentationConfig(.useControlName("Change workspace settings"), .doNotReportStateVariable)
    }
}

private struct SettingsValueInput: View {
    let key: String
    @Binding var value: CRMValue
    private var label: String { LeadCriteria.label(key.replacingOccurrences(of: "_", with: " ")) }
    private var text: Binding<String> { Binding(get: { value.string }, set: { value = .text($0) }) }
    @ViewBuilder var body: some View {
        if key == "id" {
            LabeledContent("Identifier", value: value.string)
        } else if let choices = [
            "type": ["text", "textarea", "number", "date", "phone", "select", "multiSelect", "checkbox"],
            "group": ["fit", "intent", "risk"], "insightMode": ["manual", "automatic"],
        ][key] {
            Picker(label, selection: text.trackingSelection("Change workspace settings")) {
                ForEach(choices, id: \.self) { Text(LeadCriteria.label($0)).tag($0) }
            }.withCustomInstrumentationConfig(.useControlName("Change workspace settings"), .doNotReportStateVariable)
        } else if key == "weeklyDay" {
            Picker(
                "Weekly digest day",
                selection: Binding(get: { Int(value.string) ?? 1 }, set: { value = .integer($0) }).trackingSelection(
                    "Weekly digest day")
            ) {
                ForEach(0..<7) { index in
                    Text(Calendar.current.weekdaySymbols[index]).tag(index)
                }
            }.withCustomInstrumentationConfig(.useControlName("Weekly digest day"), .doNotReportStateVariable)
        } else {
            switch value {
            case .bool(let flag):
                Toggle(label, isOn: Binding(get: { flag }, set: { value = .bool($0) }).trackingSelection("Change workspace settings"))
                    .withCustomInstrumentationConfig(.useControlName("Change workspace settings"), .doNotReportStateVariable)
            case .number, .null:
                LabeledContent(label) {
                    TextField("Optional", text: Binding(get: { value.string }, set: { value = Int($0).map(CRMValue.integer) ?? .null }))
                        .trackInputFocus("Focus workspace settings input").keyboardType(.numberPad).multilineTextAlignment(.trailing)
                }
            case .text:
                LabeledContent(label) {
                    TextField(label, text: text, axis: .vertical).trackInputFocus("Focus workspace settings input")
                        .multilineTextAlignment(.trailing).trackInputFocus("Focus workspace setting")
                }
            case .object(let fields):
                DisclosureGroup(label) {
                    ForEach(fields.keys.sorted(), id: \.self) { k in
                        SettingsValueInput(
                            key: k,
                            value: Binding(
                                get: { value[k] },
                                set: { updated in
                                    var obj = value.fields
                                    obj[k] = updated
                                    value = .object(obj)
                                }))
                    }
                }.withCustomInstrumentationConfig(.useControlName("Change workspace settings"), .doNotReportStateVariable)
            case .list:
                DisclosureGroup(label) {
                    ForEach(Array(value.entries.indices), id: \.self) { i in
                        if i < value.entries.count {
                            let item = value.entries[i]
                            let binding = Binding<CRMValue>(
                                get: { value.entries.indices.contains(i) ? value.entries[i] : .null },
                                set: { updated in
                                    var list = value.entries
                                    guard list.indices.contains(i) else { return }
                                    list[i] = updated
                                    value = .list(list)
                                })
                            if case .object = item {
                                SettingsValueInput(key: item["label"].string, value: binding)
                            } else {
                                TextField(
                                    "Value",
                                    text: Binding(get: { binding.wrappedValue.string }, set: { binding.wrappedValue = .text($0) })
                                ).trackInputFocus("Focus workspace settings input")
                            }
                        }
                    }
                    .onMove { from, to in
                        var list = value.entries
                        list.move(fromOffsets: from, toOffset: to)
                        value = .list(list)
                    }
                    .onDelete { ix in
                        var list = value.entries
                        list.remove(atOffsets: ix)
                        value = .list(list)
                    }
                    Button("Add " + (key == "customFields" ? "field" : key == "factors" ? "factor" : "value")) {
                        MobileTelemetry.action("Select workspace settings")

                        let id = UUID().uuidString.lowercased().replacingOccurrences(of: "-", with: "")
                        let new: CRMValue
                        if key == "customFields" {
                            new = .object([
                                "id": .text("cf_" + id), "label": .text("New field"), "type": .text("text"), "options": .list([]),
                                "required": .bool(false), "deleted": .bool(false),
                            ])
                        } else if key == "factors" {
                            new = .object([
                                "id": .text("f_" + id), "label": .text("New factor"), "group": .text("fit"), "weight": .integer(10),
                                "description": .text(""), "enabled": .bool(true),
                            ])
                        } else {
                            new = .text("")
                        }
                        value = .list(value.entries + [new])
                    }.withCustomInstrumentationConfig(.useControlName("Select workspace settings"), .doNotReportStateVariable)
                }.withCustomInstrumentationConfig(.useControlName("Change workspace settings"), .doNotReportStateVariable).toolbar {
                    EditButton()
                }
            }
        }
    }
}

struct CRMAction: View {
    let title: String, path: String, method: String
    let actionName: StaticString
    let payload: CRMValue
    let confirms: Bool, keyed: Bool
    var didFinish: (CRMValue) -> Void
    @EnvironmentObject private var session: AppSession
    @State private var confirming = false
    @State private var busy = false
    @State private var key = UUID()
    @State private var error: String?
    init(
        _ label: StaticString, path: String, method: String = "POST", payload: CRMValue, confirms: Bool = false, keyed: Bool = true,
        didFinish: @escaping (CRMValue) -> Void = { _ in }
    ) {
        self.title = String(describing: label)
        self.actionName = label
        self.path = path
        self.method = method
        self.payload = payload
        self.confirms = confirms
        self.keyed = keyed
        self.didFinish = didFinish
    }
    var body: some View {
        Button(title, role: method == "DELETE" ? .destructive : nil) {
            MobileTelemetry.action("Select workspace settings")

            if confirms { confirming = true } else { Task { await submit() } }
        }.withCustomInstrumentationConfig(.useControlName("Select workspace settings"), .doNotReportStateVariable).disabled(
            busy || session.api == nil
        )
        .withCustomInstrumentationConfig(.useControlName("Workspace action"), .doNotReportStateVariable)
        .confirmationDialog(title + "?", isPresented: $confirming, titleVisibility: .visible) {
            Button(title, role: method == "DELETE" ? .destructive : nil) {
                MobileTelemetry.action("Select workspace settings")
                Task { await submit() }
            }.withCustomInstrumentationConfig(.useControlName("Select workspace settings"), .doNotReportStateVariable)
            Button("Cancel", role: .cancel) {
                MobileTelemetry.action("Cancel")
            }.withCustomInstrumentationConfig(.useControlName("Cancel"), .doNotReportStateVariable)
        }
        .onValueChange(of: payload) { _ in key = UUID() }
        .repError($error)
    }
    private func submit() async {
        guard let api = session.api, !busy else { return }
        busy = true
        defer { busy = false }
        MobileTelemetry.action(actionName)
        do {
            let response: CRMValue = try await api.request(path, method: method, body: payload, idempotencyKey: keyed ? key : nil)
            key = UUID()
            didFinish(response)
        } catch { self.error = error.localizedDescription }
    }
}
