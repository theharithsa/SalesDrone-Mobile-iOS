import Dynatrace
import SwiftUI

@MainActor
protocol MobileMonitoringAgent {
    func start()
    func applyConsent(_ enabled: Bool, completion: @escaping (Bool) -> Void)
    func identify(_ email: String?)
    func endVisit()
    func recordAction(_ name: StaticString)
}

private struct OneAgentMonitoring: MobileMonitoringAgent {
    func start() {
        Dynatrace.startupWithInfoPlistSettings()
        // SwiftUI controls report their semantic action at activation. Keep the SDK's
        // separate touch, navigation and request events without a second UIView action.
        Dynatrace.setAutomaticUserActionDetectionEnabled(false)
        MobileAPITelemetry.installURLRedaction()
    }

    func applyConsent(_ enabled: Bool, completion: @escaping (Bool) -> Void) {
        let options = Dynatrace.userPrivacyOptions()
        options.dataCollectionLevel = enabled ? .userBehavior : .off
        options.crashReportingOptedIn = false
        options.screenRecordOptedIn = false
        Dynatrace.applyUserPrivacyOptions(options) { success in
            DispatchQueue.main.async { completion(success) }
        }
    }

    func identify(_ email: String?) { Dynatrace.identifyUser(email) }
    func endVisit() { Dynatrace.endVisit() }

    func recordAction(_ name: StaticString) {
        let config = DTXUserActionConfiguration(customName: String(describing: name))
        // The record measures a control activation. Complete it immediately so another tap
        // can begin its own action while the previous operation's requests are still in flight.
        Dynatrace.createUserAction(configuration: config).complete()
    }
}

@MainActor
final class MobileTelemetry: ObservableObject {
    static let shared: MobileTelemetry = {
        let environment = ProcessInfo.processInfo.environment
        let testing = environment["SALESDRONE_UI_TEST_SUITE"] != nil
            || environment["XCTestConfigurationFilePath"] != nil || NSClassFromString("XCTestCase") != nil
        return MobileTelemetry(defaults: .standard, agent: OneAgentMonitoring(), available: !testing)
    }()

    static var isCollectionEnabled: Bool { shared.enabled }
    static var collectionGeneration: UInt { shared.generation }
    static func action(_ name: StaticString) {
        if shared.enabled { shared.agent.recordAction(name) }
    }

    @Published private(set) var enabled = false
    @Published private(set) var applying = false
    @Published private(set) var errorMessage: String?
    private(set) var generation: UInt = 0
    private let defaults: UserDefaults
    private let agent: MobileMonitoringAgent
    private let available: Bool
    private let consentKey = "monitoring.dynatrace.usageConsent"
    private var started = false
    private var uid: String?
    private var email: String?

    init(defaults: UserDefaults, agent: MobileMonitoringAgent, available: Bool = true) {
        self.defaults = defaults
        self.agent = agent
        self.available = available
    }

    func activate() {
        guard available, !applying else { return }
        let requested = defaults.object(forKey: consentKey) as? Bool ?? true
        if requested != enabled || errorMessage != nil { applyPreference(requested) }
        else if enabled, let email { agent.identify(email) }
    }

    func setConsent(_ requested: Bool) {
        guard available, !applying else { return }
        defaults.set(requested, forKey: consentKey)
        applyPreference(requested)
    }

    private func applyPreference(_ requested: Bool) {
        generation &+= 1
        if enabled && !requested {
            enabled = false
            agent.identify(nil)
            agent.endVisit()
        }
        if !started {
            guard requested else { return }
            agent.start()
            started = true
        }
        errorMessage = nil
        applying = true
        agent.applyConsent(requested) { [weak self] success in
            guard let self else { return }
            self.applying = false
            self.enabled = success && requested
            if self.enabled, let email = self.email { self.agent.identify(email) }
            if !success { self.errorMessage = "Your monitoring preference could not be applied. Try again." }
        }
    }

    func updateIdentity(uid: String?, email: String?) {
        guard uid != self.uid || email != self.email else { return }
        generation &+= 1
        if enabled && self.uid != nil {
            agent.identify(nil)
            agent.endVisit()
        }
        self.uid = uid
        self.email = uid == nil ? nil : email
        if enabled, let email = self.email { agent.identify(email) }
    }
}
