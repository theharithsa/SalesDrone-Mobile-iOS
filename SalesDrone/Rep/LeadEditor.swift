import Dynatrace
import SwiftUI

struct LeadEditor: View {
    @EnvironmentObject private var store: RepStore
    @EnvironmentObject private var session: AppSession
    @Environment(\.dismiss) private var dismiss
    @State private var original: RepLead
    @State private var draft: RepLead
    @State private var busy = false
    @State private var comment = ""
    @State private var message: String?
    @State private var needsReview = false
    @State private var latest: RepLead?

    init(lead: RepLead) {
        _original = State(initialValue: lead)
        _draft = State(initialValue: lead)
    }

    private var changes: RepLeadPatch { RepLeadPatch(original: original, edited: draft, comment: comment) }
    private var available: Bool {
        session.can("leads:edit") && store.lead(original.id)?.archived == false
    }
    private func visible(_ key: String) -> Bool { store.fieldConfig?.hiddenFields?.contains(key) != true }
    private func label(_ key: String, _ fallback: String) -> String { store.fieldConfig?.labels?[key] ?? fallback }

    private var custom: [RepCustomField] { store.fieldConfig?.customFields?.filter { !$0.deleted } ?? [] }
    private var extra: [String] { ["location", "zone", "enquiryDate", "initialDiscussion"] + custom.map(\.id) }
    @ViewBuilder private func editField(_ key: String) -> some View {
        if key == "stage" || visible(key) {
            switch key {
            case "name": contactField(key, "Name", $draft.name).textContentType(.name)
            case "company": contactField(key, "Company", $draft.company).textContentType(.organizationName)
            case "phone": contactField(key, "Phone", $draft.phone).textContentType(.telephoneNumber).keyboardType(.phonePad)
            case "email":
                contactField(key, "Email", $draft.email).textContentType(.emailAddress).keyboardType(.emailAddress)
                    .autocorrectionDisabled().textInputAutocapitalization(.never)
            case "stage": choice(key, "Sales stage", $draft.stage)
            case "source": choice(key, "Source", $draft.source)
            case "legacyStatus":
                EnquiryStatusInput(title: label(key, "Enquiry status"), status: Binding(
                    get: { draft.legacyStatus ?? "" }, set: { draft.legacyStatus = $0 }))
            case "comments":
                TextField("New comment", text: $comment, axis: .vertical).trackInputFocus("Focus new lead comment")
            case "countryCode":
                choice(key, "Country code", Binding(get: { draft.countryCode ?? store.fields[key]?.first ?? "+91" },
                                                   set: { draft.countryCode = $0 }))
            default:
                if let path = LeadCriteria.optionalFields[key] {
                    TextField(
                        label(key, LeadCriteria.label(key)),
                        text: Binding(get: { draft[keyPath: path] ?? "" }, set: { draft[keyPath: path] = $0 })
                    ).trackInputFocus("Focus lead detail field")
                } else if let field = custom.first(where: { $0.id == key }) {
                    CustomLeadInput(field: field, values: $draft.customFields)
                }
            }
        }
    }
    var body: some View {
        Group {
            if available {
                Form {
                    let contact = ["name", "company", "phone", "email", "countryCode"]
                    let enquiry = ["source", "stage", "legacyStatus", "comments"]
                    if let order = store.fieldConfig?.fieldOrder, !order.isEmpty {
                        ForEach(RepFields.ordered(contact + enquiry + extra, by: order), id: \.self) { key in
                            editField(key)
                        }
                    } else {
                        Section("Contact") { ForEach(contact, id: \.self) { editField($0) } }
                        Section("Enquiry") { ForEach(enquiry, id: \.self) { editField($0) } }
                        Section("Lead details") { ForEach(extra, id: \.self) { editField($0) } }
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
                                    MobileTelemetry.action("Continue editing this version")
                                    draft = changes.applying(to: latest)
                                    original = latest
                                    self.latest = nil
                                    needsReview = false
                                    message = nil
                                }.withCustomInstrumentationConfig(.useControlName("Continue editing this version"))
                            } else {
                                Button("Load latest values") {
                                    MobileTelemetry.action("Load latest values")
                                    Task { await loadLatest() }
                                }.withCustomInstrumentationConfig(.useControlName("Load latest values"))
                            }
                        }
                    }
                }.disabled(busy)
            } else { RepUnavailable() }
        }
        .navigationTitle("Edit lead")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") {
                MobileTelemetry.action("Cancel")
                dismiss()
            }.disabled(busy).withCustomInstrumentationConfig(.useControlName("Cancel")) }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    MobileTelemetry.action("Save")
                    Task { await save() }
                }.withCustomInstrumentationConfig(.useControlName("Save"), .doNotReportStateVariable)
                    .disabled(!available || !changes.hasChanges || needsReview || busy)
                    .accessibilityIdentifier("leadEditor.save").withCustomInstrumentationConfig(.useControlName("Save"))
            }
        }
        .interactiveDismissDisabled(busy)
    }

    private func contactField(_ key: String, _ fallback: String, _ text: Binding<String>) -> some View {
        LabeledContent(label(key, fallback)) {
            TextField(fallback, text: text).trackInputFocus("Focus lead contact field")
                .multilineTextAlignment(.trailing)
                .accessibilityLabel(label(key, fallback))
                .accessibilityIdentifier("leadEditor." + key)
        }
    }

    private func choice(_ key: String, _ fallback: String, _ value: Binding<String>) -> some View {
        let options = store.fields[key] ?? []
        let stored = key == "stage" ? original.stage : key == "countryCode" ? original.countryCode ?? options.first ?? "+91" : original.source
        let available = options.contains(stored) ? options : [stored] + options
        return Picker(label(key, fallback), selection: value.trackingSelection("Choose lead attribute")) {
            ForEach(available, id: \.self) { Text($0.isEmpty ? "Unspecified" : $0).tag($0) }
        }.accessibilityIdentifier("leadEditor." + key).withCustomInstrumentationConfig(.useControlName("Choose lead attribute"), .doNotReportStateVariable)
    }

    private func save() async {
        guard available, !busy, !needsReview else { return }
        busy = true
        defer { busy = false }
        do {
            try await store.editLead(original, to: draft, comment: comment)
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

struct EnquiryStatusInput: View {
    let title: String
    @Binding var status: String
    @EnvironmentObject private var store: RepStore
    var body: some View {
        HStack {
            TextField(title, text: $status).trackInputFocus("Edit enquiry status")
            if let options = store.fields["legacyStatus"], !options.isEmpty {
                Menu {
                    ForEach(options, id: \.self) { option in
                        Button(option) {
                            MobileTelemetry.action("Choose enquiry status")
                            status = option
                        }.withCustomInstrumentationConfig(.useControlName("Choose enquiry status"), .doNotReportStateVariable)
                    }
                } label: {
                    Label("Suggested statuses", systemImage: "chevron.down.circle").labelStyle(.iconOnly)
                }.withCustomInstrumentationConfig(.useControlName("Open suggested statuses"), .doNotReportStateVariable)
            }
        }
    }
}
