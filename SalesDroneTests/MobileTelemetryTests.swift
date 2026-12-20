import XCTest
@testable import SalesDrone

@MainActor
final class MobileTelemetryTests: XCTestCase {
    private final class Agent: MobileMonitoringAgent {
        var starts = 0
        var choices = [Bool]()
        var tags = [String?]()
        var completion: ((Bool) -> Void)?
        func start() { starts += 1 }
        func applyConsent(_ enabled: Bool, completion: @escaping (Bool) -> Void) {
            choices.append(enabled)
            self.completion = completion
        }
        func identify(_ email: String?) { tags.append(email) }
        func endVisit() {}
        func recordAction(_ name: StaticString) {}
    }

    func testConsentAndAuthenticatedIdentityAcrossLaunchAndAccountChanges() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let agent = Agent()
        let state = MobileTelemetry(defaults: defaults, agent: agent)
        state.activate()
        state.updateIdentity(uid: "first", email: "one@example.invalid")
        XCTAssertEqual(agent.starts, 1)
        XCTAssertEqual(agent.choices, [true])
        XCTAssertNil(defaults.object(forKey: "monitoring.dynatrace.usageConsent"))
        XCTAssertTrue(agent.tags.isEmpty)

        XCTAssertFalse(state.enabled)
        state.updateIdentity(uid: "second", email: "two@example.invalid")
        agent.completion?(true)
        XCTAssertTrue(state.enabled)
        XCTAssertEqual(agent.tags, ["two@example.invalid"])
        let oldGeneration = state.generation
        state.updateIdentity(uid: nil, email: nil)
        XCTAssertGreaterThan(state.generation, oldGeneration)
        XCTAssertEqual(agent.tags, ["two@example.invalid", nil])

        let restored = MobileTelemetry(defaults: defaults, agent: agent)
        restored.activate()
        agent.completion?(true)
        restored.updateIdentity(uid: "third", email: "three@example.invalid")
        restored.activate()
        XCTAssertEqual(agent.tags.suffix(2), ["three@example.invalid", "three@example.invalid"])
        restored.setConsent(false)
        XCTAssertFalse(restored.enabled)
        XCTAssertEqual(agent.choices, [true, true, false])
        agent.completion?(true)
        let freshAgent = Agent()
        MobileTelemetry(defaults: defaults, agent: freshAgent).activate()
        XCTAssertEqual(freshAgent.starts, 0)
        XCTAssertTrue(freshAgent.choices.isEmpty)
    }

    func testFailedConsentRetriesWithoutTaggingOrStartingAgentTwice() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let agent = Agent()
        let state = MobileTelemetry(defaults: defaults, agent: agent)
        state.setConsent(true)
        state.activate()
        agent.completion?(false)
        XCTAssertFalse(state.enabled)
        XCTAssertNotNil(state.errorMessage)
        XCTAssertTrue(agent.tags.isEmpty)
        state.activate()
        agent.completion?(true)
        XCTAssertEqual(agent.starts, 1)
        XCTAssertTrue(state.enabled)
        XCTAssertNil(state.errorMessage)
    }
}
