import Dynatrace
import SwiftUI

/// Decode just the display fields. A push token is never part of the view model.
struct NotificationDevice: Decodable, Identifiable {
    let id, label: String
    let enabled: Bool
    let lastSeenAt: Date?
}

struct NotificationDevices: View {
    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var push: SalesDronePush
    @State private var revision = 0
    @State private var removing: NotificationDevice?
    @State private var busy = false
    @State private var feedback: String?
    @State private var error: String?

    var body: some View {
        WorkspaceLoad(
            revision: revision,
            load: {
                guard let api = session.api else { throw WorkspaceIssue.offline }
                let page: RepPage<NotificationDevice> = try await api.request(
                    "/devices", query: [.init(name: "limit", value: "10")])
                return page.items
            }
        ) { devices in
            List {
                if let feedback { Text(feedback).foregroundStyle(.secondary) }
                if devices.isEmpty { Text("No devices registered.") }
                ForEach(devices) { device in
                    Section {
                        Text(device.label).font(.headline)
                        if push.isRegisteredHere(device.id, for: session) { Text("This iPhone") }
                        if let date = device.lastSeenAt { LabeledContent("Last seen", value: date.formatted()) }
                        if !device.enabled { Text("Needs re-enabling").foregroundStyle(.secondary) }
                        Button("Send test") {
                            MobileTelemetry.action("Send notification test")
                            Task { await update(device, revoke: false) }
                        }.withCustomInstrumentationConfig(.useControlName("Send notification test"), .doNotReportStateVariable)
                            .disabled(!device.enabled)
                        Button("Revoke", role: .destructive) {
                            MobileTelemetry.action("Review device removal")
                            removing = device
                        }.withCustomInstrumentationConfig(.useControlName("Review device removal"), .doNotReportStateVariable)
                    }
                }
            }
        }.navigationTitle("Registered devices")
            .disabled(busy)
            .repError($error)
            .alert(
                "Revoke notifications?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                presenting: removing
            ) { device in
                Button("Revoke device", role: .destructive) {
                    MobileTelemetry.action("Revoke notification device")
                    Task { await update(device, revoke: true) }
                }.withCustomInstrumentationConfig(.useControlName("Revoke notification device"), .doNotReportStateVariable)
            } message: { device in
                Text("Stop sending SalesDrone notifications to \(device.label)?")
            }
    }

    @MainActor private func update(_ device: NotificationDevice, revoke: Bool) async {
        guard !busy, let api = session.api, UUID(uuidString: device.id) != nil else { return }
        busy = true
        feedback = nil
        defer { busy = false }
        do {
            if revoke && push.isRegisteredHere(device.id, for: session) {
                try await push.disable(session)
            } else {
                let path = "/devices/" + device.id + (revoke ? "" : "/test")
                let _: APIEmpty = try await api.request(path, method: revoke ? "DELETE" : "POST", body: [String: String]())
            }
            feedback = revoke ? "Device removed." : "Test sent to the delivery service."
            if revoke { revision += 1 }
        } catch { self.error = error.localizedDescription }
    }
}
