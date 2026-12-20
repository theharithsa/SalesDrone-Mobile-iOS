import Dynatrace
import SwiftUI

struct MonitoringSettings: View {
    @ObservedObject private var monitoring = MobileTelemetry.shared

    var body: some View {
        Form {
            Section {
                Toggle("Share usage data", isOn: Binding(
                    get: { monitoring.enabled },
                    set: { monitoring.setConsent($0) }
                ).trackingSelection("Share usage data"))
                .disabled(monitoring.applying)
                .accessibilityIdentifier("privacy.shareUsage").withCustomInstrumentationConfig(.useControlName("Share usage data"), .doNotReportStateVariable)
            } footer: {
                Text("Sharing is on by default. SalesDrone sends interactions, request performance and operation results to Dynatrace. Your workspace email identifies your signed-in session. You can turn sharing off at any time.")
            }
            if let message = monitoring.errorMessage {
                Section {
                    Text(message)
                    Button("Retry") {
                        MobileTelemetry.action("Retry")
                        monitoring.activate()
                    }.withCustomInstrumentationConfig(.useControlName("Retry"))
                }
            }
        }
        .navigationTitle("Usage privacy")
        .navigationBarTitleDisplayMode(.inline)
    }
}
