import Dynatrace
import SwiftUI

private struct CallNumber: Identifiable, Equatable {
    let fieldID: String
    let label: String
    let value: String
    let url: URL
    var id: URL { url }

    init?(_ contact: RepPhoneContact) {
        guard let number = contact.dialValue, let url = LeadPhone.dialURL(for: number) else { return nil }
        fieldID = contact.id
        label = contact.label
        value = contact.value
        self.url = url
    }
}

struct LeadCallButton: View {
    let lead: RepLead
    let contacts: [RepPhoneContact]
    let identifier: String
    @Binding var error: String?
    @EnvironmentObject private var store: RepStore
    @EnvironmentObject private var session: AppSession
    @Environment(\.openURL) private var openURL
    @State private var choosing = false
    @State private var requested: CallNumber?

    private var numbers: [CallNumber] {
        var seen = Set<URL>()
        return contacts.compactMap(CallNumber.init).filter { seen.insert($0.url).inserted }
    }

    private var phoneIcon: some View {
        Image(systemName: "phone").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
    }

    var body: some View {
        let choices = numbers
        if !choices.isEmpty, session.can("leads:read") {
            let name = store.displayName(for: lead)
            Group {
                if choices.count == 1 {
                    Button {
                        MobileTelemetry.action("Call lead")
                        requested = choices[0]
                    } label: {
                        phoneIcon
                    }
                    .withCustomInstrumentationConfig(.useControlName("Call lead"))
                } else {
                    Button {
                        MobileTelemetry.action("Choose lead phone number")
                        choosing = true
                    } label: {
                        phoneIcon
                    }
                    .withCustomInstrumentationConfig(.useControlName("Choose lead phone number"))
                }
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(choices.count == 1
                ? Text("Call \(name), \(choices[0].label)")
                : Text("Call \(name)"))
            .accessibilityHint(choices.count == 1 ? Text("Opens Phone") : Text("Choose which number to call"))
            .accessibilityIdentifier(identifier)
            .withCustomInstrumentationConfig(.useControlName("Call lead"))
            .disabled(requested != nil)
            .confirmationDialog("Choose a phone number", isPresented: $choosing, titleVisibility: .visible) {
                ForEach(choices) { number in
                    Button {
                        MobileTelemetry.action("Call selected lead number")
                        requested = number
                    } label: { Text(verbatim: "\(number.label) · \(number.value)") }
                    .accessibilityIdentifier("lead.phone.choice")
                    .withCustomInstrumentationConfig(.useControlName("Call selected lead number"))
                }
                Button("Cancel", role: .cancel) {
                    MobileTelemetry.action("Cancel phone selection")
                }.withCustomInstrumentationConfig(.useControlName("Cancel phone selection"))
            }
            .task(id: requested) {
                guard let selected = requested else { return }
                defer { requested = nil }
                do {
                    let latest = try await store.leadForCall(lead.id)
                    try Task.checkCancellation()
                    let current = store.phoneContacts(for: latest)
                    guard session.can("leads:read"), current.contains(where: { contact in
                        contact.id == selected.fieldID && contact.dialValue.flatMap(LeadPhone.dialURL(for:)) == selected.url
                    }) else {
                        error = "The contact details changed. Review the lead before calling."
                        return
                    }
                    openURL(selected.url) { accepted in
                        if !accepted { error = "The call was not started." }
                    }
                } catch is CancellationError {
                    return
                } catch {
                    self.error = error.localizedDescription
                }
            }
        }
    }
}
