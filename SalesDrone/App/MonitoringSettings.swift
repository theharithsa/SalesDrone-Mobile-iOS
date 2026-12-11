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
                Text("SalesDrone sends taps, navigation, request performance and operation results to Dynatrace when sharing is on. After sign-in, your workspace email identifies your session.")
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
