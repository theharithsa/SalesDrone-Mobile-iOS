import XCTest
@testable import SalesDrone

@MainActor
final class AppStartupTests: XCTestCase {
    func testMemberWaitsForRestorationAndFirstTodaySnapshot() async throws {
        let fixture = RefreshFixture()
        let authGate = AuthorizationGate(started: expectation(description: "Waiting for account restoration"))
        let todayGate = AuthorizationGate(started: expectation(description: "Awaiting first Today response"))
        let auth = RestoringMember(gate: authGate, api: fixture.api)
        fixture.response = "updated"
        fixture.gate = todayGate
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let agent = MobileTelemetryTests.Agent()
        let monitoring = MobileTelemetry(defaults: defaults, agent: agent)
        monitoring.activate()
        agent.completion?(true)
        let session = AppSession(defaults: defaults, monitoring: monitoring, auth: auth)
        let restoration = Task { await session.restore(rep: fixture.store) }

        await fulfillment(of: [authGate.started], timeout: 5)
        XCTAssertEqual(session.startup, .loading)
        XCTAssertNil(session.profile)
        XCTAssertTrue(agent.tags.isEmpty)
        authGate.open()

        await fulfillment(of: [todayGate.started], timeout: 5)
        XCTAssertEqual(session.mode, .live)
        XCTAssertEqual(session.startup, .loading)
        XCTAssertTrue(fixture.store.leads.isEmpty)
        todayGate.open()

        await restoration.value
        XCTAssertEqual(session.startup, .ready)
        XCTAssertEqual(session.mode, .live)
        XCTAssertEqual(fixture.store.leads.map(\.name), ["Updated lead"])
        XCTAssertEqual(agent.tags, ["member@example.invalid"])
        session.signOut(rep: fixture.store)
        XCTAssertEqual(agent.tags, ["member@example.invalid", nil])
    }

    func testNewSessionKeepsRestorationSeparateFromConfirmedSignOut() async throws {
        let suite = "SalesDrone.StartupTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let session = AppSession(defaults: defaults, enableLive: false)
        let store = RepStore(defaults: defaults)

        XCTAssertEqual(session.startup, .loading)
        await session.restore(rep: store)
        XCTAssertEqual(session.startup, .ready)
        XCTAssertEqual(session.mode, .signedOut)
        XCTAssertTrue(store.leads.isEmpty)
    }

    func testRestoredDemoPublishesReadyAfterTodayDataAndSignOutClearsIt() async throws {
        let suite = "SalesDrone.StartupTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = RepStore(defaults: defaults)
        let first = AppSession(defaults: defaults, enableLive: false)
        await first.restore(rep: store)
        first.enterDemo(rep: store)

        let reopened = AppSession(defaults: defaults, enableLive: false)
        let restoredStore = RepStore(defaults: defaults)
        XCTAssertEqual(reopened.startup, .loading)
        await reopened.restore(rep: restoredStore)
        XCTAssertEqual(reopened.mode, .demo)
        XCTAssertEqual(reopened.startup, .ready)
        XCTAssertFalse(restoredStore.leads.isEmpty)

        reopened.signOut(rep: restoredStore)
        XCTAssertEqual(reopened.mode, .signedOut)
        XCTAssertEqual(reopened.startup, .ready)
        XCTAssertTrue(restoredStore.leads.isEmpty)
        await reopened.restore(rep: restoredStore)
        XCTAssertEqual(reopened.mode, .signedOut)
    }
}


@MainActor
private final class RestoringMember: SessionAuthenticating {
    let gate: AuthorizationGate
    let api: SalesDroneAPI

    init(gate: AuthorizationGate, api: SalesDroneAPI) {
        self.gate = gate
        self.api = api
    }

    func restore() async throws -> LiveProfile? {
        await gate.wait()
        let json = #"{"mode":"live","identity":{"uid":"qa","email":"member@example.invalid"},"member":{"uid":"qa","role":"Rep","active":true,"scope":"All","capabilities":[]},"preferences":{}}"#
        return try JSONDecoder().decode(LiveProfile.self, from: Data(json.utf8))
    }

    func client(for profile: LiveProfile) throws -> SalesDroneAPI {
        XCTAssertTrue(profile.isMember)
        return api
    }
    func googlePhotoURL(for uid: String) -> URL? { nil }
    func signOut() throws {}
    func handle(_ url: URL) -> Bool { false }
    func signIn() async throws -> LiveProfile { throw URLError(.unsupportedURL) }
    func acceptInvitation(_ profile: LiveProfile) async throws -> LiveProfile { throw URLError(.unsupportedURL) }
}
