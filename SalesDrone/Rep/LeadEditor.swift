import SwiftUI

struct LeadEditor: View {
    @EnvironmentObject private var store: RepStore
    @EnvironmentObject private var session: AppSession
    @Environment(\.dismiss) private var dismiss
    @State private var original: RepLead
    @State private var draft: RepLead
    @State private var busy = false
    @State private var message: String?
    @State private var needsReview = false
    @State private var latest: RepLead?

    init(lead: RepLead) {
        _original = State(initialValue: lead)
        _draft = State(initialValue: lead)
    }

    private var changes: RepLeadPatch { RepLeadPatch(original: original, edited: draft) }
    private var available: Bool {
        session.can("leads:edit") && store.lead(original.id)?.archived == false
    }
    private func visible(_ key: String) -> Bool { store.fieldConfig?.hiddenFields?.contains(key) != true }
    private func label(_ key: String, _ fallback: String) -> String { store.fieldConfig?.labels?[key] ?? fallback }

    var body: some View {
        Group {
            if available {
                Form {
                    Section("Contact") {
                        if visible("name") {
                            contactField("name", "Name", $draft.name).textContentType(.name)
                        }
                        if visible("company") {
                            contactField("company", "Company", $draft.company).textContentType(.organizationName)
                        }
                        if visible("phone") {
                            contactField("phone", "Phone", $draft.phone).textContentType(.telephoneNumber).keyboardType(.phonePad)
                        }
                        if visible("email") {
                            contactField("email", "Email", $draft.email).textContentType(.emailAddress).keyboardType(.emailAddress)
                                .autocorrectionDisabled().textInputAutocapitalization(.never)
                        }
                    }
                    if visible("source") || visible("stage") {
                        Section("Enquiry") {
                            if visible("source") { choice("source", "Source", $draft.source) }
                            if visible("stage") { choice("stage", "Sales stage", $draft.stage) }
                        }
                    }
                    if let message { Section { Text(message).foregroundStyle(.secondary) } }
                    if needsReview {
                        Section("Latest saved values") {
                            if let latest {
                                if changes.name != nil { LabeledContent(label("name", "Name"), value: latest.name) }
                                if changes.company != nil { LabeledContent(label("company", "Company"), value: latest.company) }
                                if changes.phone != nil { LabeledContent(label("phone", "Phone"), value: latest.phone) }
                                if changes.email != nil { LabeledContent(label("email", "Email"), value: latest.email) }
                                if changes.source != nil { LabeledContent(label("source", "Source"), value: latest.source) }
                                if changes.stage != nil { LabeledContent(label("stage", "Sales stage"), value: latest.stage) }
                                Button("Continue editing this version") {
                                    draft = changes.applying(to: latest)
                                    original = latest
                                    self.latest = nil
                                    needsReview = false
                                    message = nil
                                }
                            } else {
                                Button("Load latest values") { Task { await loadLatest() } }
                            }
                        }
                    }
                }.disabled(busy)
            } else { RepUnavailable() }
        }
        .navigationTitle("Edit lead")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(busy) }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { Task { await save() } }
                    .disabled(!available || !changes.hasChanges || needsReview || busy)
                    .accessibilityIdentifier("leadEditor.save")
            }
        }
        .interactiveDismissDisabled(busy)
    }

    private func contactField(_ key: String, _ fallback: String, _ text: Binding<String>) -> some View {
        LabeledContent(label(key, fallback)) {
            TextField(fallback, text: text)
                .multilineTextAlignment(.trailing)
                .accessibilityLabel(label(key, fallback))
                .accessibilityIdentifier("leadEditor." + key)
        }
    }

    private func choice(_ key: String, _ fallback: String, _ value: Binding<String>) -> some View {
        let options = store.fields[key] ?? []
        let stored = key == "stage" ? original.stage : original.source
        let available = options.contains(stored) ? options : [stored] + options
        return Picker(label(key, fallback), selection: value) {
            ForEach(available, id: \.self) { Text($0.isEmpty ? "Unspecified" : $0).tag($0) }
        }.accessibilityIdentifier("leadEditor." + key)
    }

    private func save() async {
        guard available, !busy, !needsReview else { return }
        busy = true
        defer { busy = false }
        do {
            try await store.editLead(original, to: draft)
            dismiss()
        } catch {
            if (error as? APIError)?.code == "STALE_VERSION" || error as? RepIssue == .conflict {
                needsReview = true
                message = "This lead changed while you were editing. Review the latest values before saving."
                await loadLatest()
            } else { message = error.localizedDescription }
        }
    }

    private func loadLatest() async {
        do {
            try await store.loadDetail(original.id)
            latest = store.lead(original.id)
        } catch { message = error.localizedDescription }
    }
}
