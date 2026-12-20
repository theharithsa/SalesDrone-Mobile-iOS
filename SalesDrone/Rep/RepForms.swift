import Dynatrace
import SwiftUI

private struct EntryToolbar: ViewModifier {
    let label: String
    let allowed: Bool
    let action: () async throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var busy = false
    @State private var error: String?
    func body(content: Content) -> some View {
        content.disabled(busy)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("Cancel") {
                    MobileTelemetry.action("Cancel")
                    dismiss()
                }.disabled(busy).withCustomInstrumentationConfig(.useControlName("Cancel")) }
                ToolbarItem(placement:.confirmationAction) {
                    Button(label) {
                        MobileTelemetry.action("Save entry")
                        guard !busy else { return }
                        busy = true
                        Task {
                            do { try await action(); dismiss() }
                            catch is CancellationError {}
                            catch { self.error = error.localizedDescription }
                            busy = false
                        }
                    }.accessibilityIdentifier("rep.save").disabled(!allowed || busy).withCustomInstrumentationConfig(.useControlName("Save entry"))
                }
            }
            .interactiveDismissDisabled(busy).navigationBarTitleDisplayMode(.inline)
            .repError($error)
    }
}

private struct EntryIdentity: View {
    let lead: RepLead
    @EnvironmentObject private var store: RepStore
    var body: some View {
        VStack(alignment:.leading,spacing:3) {
            Text(store.displayName(for: lead)).font(.title.weight(.semibold))
            Text(lead.company).font(.subheadline).foregroundStyle(.secondary)
        }.listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top:4,leading:0,bottom:0,trailing:0))
    }
}

struct CallForm: View {
    let id: String
    @EnvironmentObject private var store: RepStore
    @EnvironmentObject private var session: AppSession
    @State private var key = UUID()
    @State private var draft = RepActivityDraft(expectedVersion:0)
    @State private var follow = false
    @State private var minutes = 0
    @State private var next = RepReminderDraft()
    private var activeDraft: RepActivityDraft {
        var data = draft
        data.durationSeconds = minutes == 0 ? nil : minutes*60
        var task = next
        task.timezone = session.preferences.timezone
        data.followUp = follow ? task : nil
        return data
    }
    private var allowed: Bool {
        session.can("activities:write") && store.lead(id)?.canContact == true && draft.outcome != nil &&
            (!follow || (!next.title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && draft.disposition != "Do not contact"))
    }
    var body: some View {
        Group {
            if let lead = store.lead(id) {
                Form {
                    EntryIdentity(lead:lead)
                    Section {
                        Picker("Outcome",selection:$draft.outcome.trackingSelection("Outcome")) {
                            ForEach(store.fields["outcome"] ?? [],id:\.self) { Text($0).tag(Optional($0)) }
                        }.withCustomInstrumentationConfig(.useControlName("Outcome"), .doNotReportStateVariable)
                        Picker("Disposition",selection:$draft.disposition.trackingSelection("Disposition")) {
                            ForEach(store.fields["disposition"] ?? [],id:\.self) { Text($0).tag(Optional($0)) }
                        }.withCustomInstrumentationConfig(.useControlName("Disposition"), .doNotReportStateVariable)
                        TrackedDisclosure("Toggle call details", title: Text("Duration & stage")) {
                            Stepper("Duration: \(minutes) min",value:$minutes.trackingSelection("Choose call duration"),in:0...1440).withCustomInstrumentationConfig(.useControlName("Choose call duration"), .doNotReportStateVariable)
                            if session.can("leads:edit") {
                                Picker("Sales stage",selection:$draft.stage.trackingSelection("Sales stage")) {
                                    Text(lead.stage).tag(String?.none)
                                    ForEach((store.fields["stage"] ?? []).filter { $0 != lead.stage },id:\.self) { Text($0).tag(Optional($0)) }
                                }.withCustomInstrumentationConfig(.useControlName("Sales stage"), .doNotReportStateVariable)
                            } else { LabeledContent("Sales stage",value:lead.stage) }
                        }
                    }
                    Section("Call notes") {
                        TextField("Add a note",text:$draft.notes,axis:.vertical).trackInputFocus("Focus call note").lineLimit(2...6)
                            .accessibilityIdentifier("call.notes")
                    }
                    if session.can("tasks:write") {
                        Section {
                            Toggle("Schedule a follow-up", isOn: $follow.animation().trackingSelection("Schedule a follow-up"))
                                .withCustomInstrumentationConfig(.useControlName("Schedule a follow-up"), .doNotReportStateVariable)
                                .accessibilityIdentifier("call.followUp")
                                .disabled(draft.disposition == "Do not contact").withCustomInstrumentationConfig(.useControlName("Schedule a follow-up"), .doNotReportStateVariable)
                            if follow {
                                TextField("Next action",text:$next.title).trackInputFocus("Focus follow-up title").accessibilityIdentifier("call.nextAction")
                                DatePicker("Remind me",selection:$next.dueAt.trackingSelection("Remind me")).withCustomInstrumentationConfig(.useControlName("Remind me"), .doNotReportStateVariable)
                            }
                        } footer: { if follow { Text(session.preferences.timezone) } }
                    }
                }
                .onAppear {
                    guard draft.expectedVersion == 0 else { return }
                    draft.expectedVersion = lead.version
                    draft.outcome = store.fields["outcome"]?.first
                    draft.disposition = store.fields["disposition"]?.first
                }
                .onValueChange(of:draft.disposition) { v in if v == "Do not contact" { follow = false } }
            } else { RepUnavailable() }
        }
        .environment(\.timeZone,TimeZone(identifier:session.preferences.timezone) ?? .current)
        .navigationTitle("Log call")
        .onValueChange(of:activeDraft) { _ in key = UUID() }
        .modifier(EntryToolbar(label:"Save",allowed:allowed) {
            try await store.saveActivity(activeDraft,for:id,key:key)
        })
    }
}

struct CommentForm: View {
    let lead: RepLead
    @EnvironmentObject private var store: RepStore
    @State private var notes = ""
    @State private var key = UUID()
    var body: some View {
        Form {
            EntryIdentity(lead:lead)
            Section("Comment") {
                TextField("Add a comment",text:$notes,axis:.vertical).trackInputFocus("Focus comment").lineLimit(3...8)
            }
        }.navigationTitle("Add comment")
        .onValueChange(of:notes) { _ in key = UUID() }
        .modifier(EntryToolbar(label:"Save",allowed:!notes.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty) {
            try await store.saveActivity(.init(type:"note",notes:notes,expectedVersion:lead.version),for:lead.id,key:key)
        })
    }
}

struct ReminderForm: View {
    let leadID: String?
    @State private var draft = RepReminderDraft()
    @State private var key = UUID()
    @EnvironmentObject private var store: RepStore
    @EnvironmentObject private var session: AppSession
    var body: some View {
        Form {
            if let id = leadID, let lead = store.lead(id) { EntryIdentity(lead:lead) }
            Section("Reminder") {
                TextField("What do you need to do?",text:$draft.title,axis:.vertical).trackInputFocus("Focus reminder title")
                Picker("Task type",selection:$draft.kind.trackingSelection("Task type")) {
                    if leadID.flatMap({store.lead($0)})?.canContact != false {
                        Text("Outreach").tag("outreach")
                    }
                    Text("Administrative").tag("administrative")
                }.withCustomInstrumentationConfig(.useControlName("Task type"), .doNotReportStateVariable)
                if leadID != nil, session.can("assignments:write"), session.can("leads:edit") {
                    AssigneePicker(
                        selected: Binding(get: { draft.recipientUid ?? "" }, set: { draft.recipientUid = $0.isEmpty ? nil : $0 }),
                        empty: "Myself")
                }
                if leadID == nil { Label("Private reminder",systemImage:"lock").font(.footnote).foregroundStyle(.secondary) }
            }
            Section {
                DatePicker("Date",selection:$draft.dueAt.trackingSelection("Date"),displayedComponents:.date).datePickerStyle(.graphical).withCustomInstrumentationConfig(.useControlName("Date"), .doNotReportStateVariable)
                DatePicker("Time",selection:$draft.dueAt.trackingSelection("Time"),displayedComponents:.hourAndMinute).withCustomInstrumentationConfig(.useControlName("Time"), .doNotReportStateVariable)
            } header: { Text("Due date") } footer: { Text(session.preferences.timezone) }
        }.navigationTitle("New reminder")
        .environment(\.timeZone,TimeZone(identifier:session.preferences.timezone) ?? .current)
        .onAppear {
            draft.leadId = leadID
            draft.timezone = session.preferences.timezone
            if leadID == nil || leadID.flatMap({store.lead($0)})?.canContact == false { draft.kind = "administrative" }
        }
        .onValueChange(of:draft) { _ in key = UUID() }
        .modifier(EntryToolbar(label:"Add",allowed:session.can("tasks:write") && !draft.title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty) {
            try await store.addReminder(draft,key:key)
        })
    }
}

struct EnquiryForm: View {
    @State private var draft = RepEnquiryDraft()
    @State private var key = UUID()
    var company = ""
    @Environment(\.dismiss) private var dismiss
    @State private var again = false
    @State private var busy = false
    @State private var error: String?
    @State private var duplicate = false
    @EnvironmentObject private var store: RepStore
    @EnvironmentObject private var session: AppSession
    private var custom: [RepCustomField] { (store.fieldConfig?.customFields ?? []).filter { !$0.deleted } }
    private func visible(_ field: String) -> Bool { !(store.fieldConfig?.hiddenFields ?? []).contains(field) }
    private func label(_ key: String,_ fallback: String) -> String { store.fieldConfig?.labels?[key] ?? fallback }
    private var complete: Bool {
        guard draft.phone.filter(\.isNumber).count >= 7 else { return false }
        return custom.allSatisfy { field in
            let value = draft.customFields[field.id]
            if field.required && (value?.display.isEmpty ?? true) { return false }
            if field.type == "number", let value, value != .empty, case .text = value { return false }
            return true
        }
    }
    private func save() async {
        guard !busy, complete else { return }
        busy = true
        defer { busy = false }
        do {
            var submitted = draft
            submitted.timezone = session.preferences.timezone
            try await store.createEnquiry(submitted, key: key.uuidString)
            if again { draft = RepEnquiryDraft(); draft.company = company; duplicate = false; key = UUID() } else { dismiss() }
        } catch {
            duplicate = (error as? APIError)?.code == "DUPLICATE" || error as? RepIssue == .duplicate
            self.error = error.localizedDescription
        }
    }
    @ViewBuilder private func enquiryField(_ key: String) -> some View {
        if key == "phone" || visible(key) {
            switch key {
            case "name":
                LabeledContent(label(key, "Name")) {
                    TextField("Name", text: $draft.name).trackInputFocus("Focus enquiry name").textContentType(.name)
                        .multilineTextAlignment(.trailing).accessibilityIdentifier("enquiry.name")
                }
            case "company":
                LabeledContent(label(key, "Company")) {
                    TextField("Company", text: $draft.company).trackInputFocus("Focus enquiry company").textContentType(
                        .organizationName
                    ).multilineTextAlignment(.trailing).accessibilityIdentifier("enquiry.company")
                }
            case "phone":
                LabeledContent(label(key, "Phone")) {
                    TextField("Required", text: $draft.phone).trackInputFocus("Focus enquiry phone").keyboardType(.phonePad)
                        .textContentType(.telephoneNumber).multilineTextAlignment(.trailing).accessibilityIdentifier("enquiry.phone")
                }
            case "email":
                LabeledContent(label(key, "Email")) {
                    TextField("Email", text: $draft.email).trackInputFocus("Focus enquiry email").keyboardType(.emailAddress)
                        .textContentType(.emailAddress).autocorrectionDisabled().textInputAutocapitalization(.never)
                        .multilineTextAlignment(.trailing)
                }
            case "stage":
                Picker(label(key, "Sales stage"), selection: $draft.stage.trackingSelection("Choose enquiry stage")) {
                    ForEach(store.fields[key] ?? ["New"], id: \.self) { Text($0).tag($0) }
                }.withCustomInstrumentationConfig(.useControlName("Choose enquiry stage"), .doNotReportStateVariable)
            case "legacyStatus":
                EnquiryStatusInput(title: label(key, "Enquiry status"), status: $draft.legacyStatus)
            case "source":
                Picker(label(key, "Source"), selection: $draft.source.trackingSelection("Choose enquiry source")) {
                    ForEach(store.fields[key] ?? [], id: \.self) { Text($0) }
                }.withCustomInstrumentationConfig(.useControlName("Choose enquiry source"), .doNotReportStateVariable)
            case "enquiryDate":
                DatePicker(
                    label(key, "Date received"), selection: $draft.enquiryDate.trackingSelection("Choose enquiry date"),
                    displayedComponents: .date
                ).withCustomInstrumentationConfig(.useControlName("Choose enquiry date"), .doNotReportStateVariable)
            case "countryCode":
                Picker(label(key, "Country code"), selection: $draft.countryCode.trackingSelection("Choose country code")) {
                    ForEach(store.fields[key] ?? [], id: \.self) { Text($0) }
                }.withCustomInstrumentationConfig(.useControlName("Choose country code"), .doNotReportStateVariable)
            case "initialDiscussion":
                TextField(label(key, "Enquiry notes"), text: $draft.notes, axis: .vertical).lineLimit(2...6).trackInputFocus(
                    "Focus enquiry notes")
            case "location": TextField(label(key, "Location"), text: $draft.location).trackInputFocus("Focus enquiry location")
            case "zone": TextField(label(key, "Zone"), text: $draft.zone).trackInputFocus("Focus enquiry zone")
            case "assignedToUid":
                if session.can("assignments:write") {
                    AssigneePicker(
                        selected: Binding(get: { draft.assignedToUid ?? "" }, set: { draft.assignedToUid = $0.isEmpty ? nil : $0 }),
                        empty: "Default owner")
                }
            default:
                if let field = custom.first(where: { $0.id == key }) { CustomLeadInput(field: field, values: $draft.customFields) }
            }
        }
    }
    var body: some View {
        Form {
            let contact = ["name", "company", "phone", "email"]
            let primary = ["source", "enquiryDate", "stage", "legacyStatus"]
            let additional = ["countryCode", "initialDiscussion", "location", "zone", "assignedToUid"]
            if let order = store.fieldConfig?.fieldOrder, !order.isEmpty {
                ForEach(RepFields.ordered(contact + primary + additional + custom.map(\.id), by: order), id: \.self) { key in
                    enquiryField(key)
                }
            } else {
                Section("Contact") { ForEach(contact, id: \.self) { enquiryField($0) } }
                Section("Enquiry") {
                    ForEach(primary, id: \.self) { enquiryField($0) }
                    TrackedDisclosure("Toggle additional enquiry fields", title: Text("Additional fields")) {
                        ForEach(additional, id: \.self) { enquiryField($0) }
                    }
                }
                if !custom.isEmpty { Section("Workspace fields") { ForEach(custom) { enquiryField($0.id) } } }
            }
            Toggle("Add another after saving", isOn: $again.trackingSelection("Add another after saving"))
                .withCustomInstrumentationConfig(.useControlName("Add another after saving"), .doNotReportStateVariable)
            if duplicate {
                Toggle(
                    "Create a separate enquiry for this contact",
                    isOn: $draft.allowDuplicate.trackingSelection("Create a separate enquiry for this contact")
                ).withCustomInstrumentationConfig(
                    .useControlName("Create a separate enquiry for this contact"), .doNotReportStateVariable)
            }
        }.environment(\.timeZone,TimeZone(identifier:session.preferences.timezone) ?? .current)
        .navigationTitle("New enquiry")
        .onAppear {
                if draft.company.isEmpty { draft.company = company }
            if let stages = store.fields["stage"], !stages.contains(draft.stage) { draft.stage = stages.first ?? "New" }
            if !((store.fields["source"] ?? []).contains(draft.source)) { draft.source = store.fields["source"]?.first ?? "" }
            if !((store.fields["countryCode"] ?? []).contains(draft.countryCode)) { draft.countryCode = store.fields["countryCode"]?.first ?? "+91" }
        }
            .onValueChange(of: draft) { _ in key = UUID() }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        MobileTelemetry.action("Cancel")
                        dismiss()
                    }.withCustomInstrumentationConfig(.useControlName("Cancel"), .doNotReportStateVariable).disabled(busy)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        MobileTelemetry.action("Add")
                        Task { await save() }
                    }.withCustomInstrumentationConfig(.useControlName("Add"), .doNotReportStateVariable).disabled(
                        !complete || busy || !session.can("leads:create")
                    ).accessibilityIdentifier("rep.save")
                }
            }.interactiveDismissDisabled(busy).repError($error)

    }
}

struct RepTaskChange: Identifiable {
    let task: RepTask
    let reschedule: Bool
    var id: String { task.id }
}

struct TaskChangeForm: View {
    let change: RepTaskChange
    @EnvironmentObject private var store: RepStore
    @EnvironmentObject private var session: AppSession
    @State private var comment = ""
    @State private var dueAt: Date

    init(change: RepTaskChange) {
        self.change = change
        _dueAt = State(initialValue:change.task.dueAt)
    }

    var body: some View {
        Form {
            Section { Text(change.task.title).font(.headline) }
            if change.reschedule {
                Section { DatePicker("Due date",selection:$dueAt.trackingSelection("Due date")).withCustomInstrumentationConfig(.useControlName("Due date"), .doNotReportStateVariable) } footer: { Text(session.preferences.timezone) }
            }
            Section("Comment") {
                TextField("Explain the change",text:$comment,axis:.vertical).trackInputFocus("Focus task change comment").lineLimit(2...6)
            }
        }
        .environment(\.timeZone,TimeZone(identifier:session.preferences.timezone) ?? .current)
        .navigationTitle(change.reschedule ? "Reschedule task" : "Complete task")
        .modifier(EntryToolbar(label:change.reschedule ? "Save" : "Complete",allowed:valid) {
            if change.reschedule { try await store.reschedule(change.task,to:dueAt,timezone:session.preferences.timezone,comment:comment) }
            else { try await store.complete(change.task,comment:comment) }
        })
    }
    private var valid: Bool {
        let note = comment.trimmingCharacters(in:.whitespacesAndNewlines)
        return !note.isEmpty && note.count <= 500 && (!change.reschedule || abs(dueAt.timeIntervalSince(change.task.dueAt)) >= 1)
    }
}
