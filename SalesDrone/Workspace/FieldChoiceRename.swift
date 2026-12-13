import Dynatrace
import SwiftUI

struct FieldChoiceRename {
    var fieldID = ""
    var from = ""
    var to = ""

    static func eligible(in config: CRMValue) -> [CRMValue] {
        config["customFields"].entries.filter {
            !$0["deleted"].enabled && ["select", "multiSelect"].contains($0["type"].string)
                && !$0["options"].entries.isEmpty
        }
    }

    func payload(for config: CRMValue) -> CRMValue? {
        let name = to.trimmingCharacters(in: .whitespacesAndNewlines)
        func normalized(_ value: String) -> String { value.precomposedStringWithCompatibilityMapping.lowercased() }
        guard config["choiceRename"]["status"].string != "Pending",
            let field = Self.eligible(in: config).first(where: { $0["id"].string == fieldID }),
            field["options"].entries.contains(.text(from)), from != name, !name.isEmpty, name.utf16.count <= 100,
            !name.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains),
            !field["options"].entries.contains(where: { $0.string != from && normalized($0.string) == normalized(name) })
        else { return nil }
        // The server requires the original option lists and migrates the matching records transactionally.
        return .object([
            "expectedVersion": config["version"], "values": config["values"],
            "renameChoice": .object(["fieldId": .text(fieldID), "from": .text(from), "to": .text(name)]),
        ])
    }
}

struct RenameChoiceSection: View {
    let original: CRMValue
    let dirty: Bool
    @Binding var busy: Bool
    let reload: () -> Void
    let save: (CRMValue) async throws -> Void
    @State private var draft = FieldChoiceRename()
    @State private var confirming = false
    @State private var error: String?

    var body: some View {
        let status = original["choiceRename"]
        let fields = FieldChoiceRename.eligible(in: original)
        let payload = draft.payload(for: original)
        if status != .null {
            Section("Last choice rename") {
                LabeledContent("Leads updated", value: status["updatedLeads"].string)
                if status["status"].string == "Pending" {
                    Text("Leads are updating in the background. Field changes will be available when the update finishes.")
                    Button("Check progress") {
                        MobileTelemetry.action("Check choice rename progress")
                        reload()
                    }.withCustomInstrumentationConfig(.useControlName("Check choice rename progress"), .doNotReportStateVariable)
                } else {
                    Text("Completed").foregroundStyle(.secondary)
                }
            }
        }
        if !fields.isEmpty && status["status"].string != "Pending" {
            Section {
                TrackedDisclosure("Open saved choice rename", title: Text("Rename a saved choice")) {
                    Picker("Field", selection: $draft.fieldID.trackingSelection("Choose field to rename")) {
                        Text("Choose").tag("")
                        ForEach(fields, id: \.self) { Text($0["label"].string).tag($0["id"].string) }
                    }.accessibilityIdentifier("rename.field")
                        .onValueChange(of: draft.fieldID) { id in draft = FieldChoiceRename(fieldID: id) }
                        .withCustomInstrumentationConfig(.useControlName("Choose field to rename"), .doNotReportStateVariable)
                    if let field = fields.first(where: { $0["id"].string == draft.fieldID }) {
                        Picker("Current choice", selection: $draft.from.trackingSelection("Choose saved option")) {
                            Text("Choose").tag("")
                            ForEach(field["options"].entries, id: \.self) { Text($0.string).tag($0.string) }
                        }.accessibilityIdentifier("rename.choice")
                            .withCustomInstrumentationConfig(.useControlName("Choose saved option"), .doNotReportStateVariable)
                        TextField("New choice name", text: $draft.to).trackInputFocus("Focus new choice name")
                        Text("Use a unique name of up to 100 characters. This updates active and archived leads.")
                            .font(.footnote).foregroundStyle(.secondary)
                        Button("Rename across leads") {
                            MobileTelemetry.action("Review choice rename")
                            confirming = true
                        }.withCustomInstrumentationConfig(.useControlName("Review choice rename"), .doNotReportStateVariable)
                            .disabled(payload == nil)
                            .confirmationDialog(
                                "Rename this choice on active and archived leads?", isPresented: $confirming,
                                titleVisibility: .visible
                            ) {
                                Button("Confirm rename") {
                                    MobileTelemetry.action("Confirm choice rename")
                                    guard let payload, !busy, !dirty else { return }
                                    busy = true
                                    Task {
                                        defer { busy = false }
                                        do { try await save(payload) } catch { self.error = error.localizedDescription }
                                    }
                                }.withCustomInstrumentationConfig(
                                    .useControlName("Confirm choice rename"), .doNotReportStateVariable)
                            }
                    }
                }
                .disabled(dirty)
                .repError($error)
            } footer: {
                if dirty { Text("Save your other field edits before renaming a choice.") }
            }
        }
    }
}
