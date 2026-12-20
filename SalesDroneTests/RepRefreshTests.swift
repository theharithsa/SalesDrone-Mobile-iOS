import XCTest
@testable import SalesDrone

@MainActor
final class RepRefreshTests: XCTestCase {
    func testInterruptedFirstReadOffersRecoveryAndCanLoadToday() async {
        let fixture = RefreshFixture()
        fixture.response = "cancelled"
        await fixture.store.startLive(api: fixture.api)
        XCTAssertNotNil(fixture.store.loadError)
        XCTAssertFalse(fixture.store.loading)
        XCTAssertTrue(fixture.store.leads.isEmpty)

        fixture.response = "updated"
        await fixture.store.refresh()
        XCTAssertNil(fixture.store.loadError)
        XCTAssertEqual(fixture.store.leads.map(\.name), ["Updated lead"])
        XCTAssertEqual(fixture.store.dashboard?.coverage.totalLeads, 1300)
    }

    func testTransportCancellationKeepsLastWorkspaceAndAllowsNextRefresh() async {
        let fixture = RefreshFixture()
        await fixture.store.startLive(api: fixture.api)
        XCTAssertEqual(fixture.store.leads.map(\.name), ["Cached lead"])

        fixture.response = "cancelled"
        await fixture.store.refresh()
        XCTAssertFalse(Task.isCancelled)
        XCTAssertNil(fixture.store.loadError)
        XCTAssertFalse(fixture.store.loading)
        XCTAssertEqual(fixture.store.leads.map(\.name), ["Cached lead"])

        fixture.response = "updated"
        await fixture.store.refresh()
        XCTAssertEqual(fixture.store.leads.map(\.name), ["Updated lead"])
        XCTAssertNil(fixture.store.loadError)
    }

    func testEndingGestureAndPullingAgainSharesOneWorkspaceRead() async {
        let fixture = RefreshFixture()
        await fixture.store.startLive(api: fixture.api)
        let gate = AuthorizationGate(started: expectation(description: "Refresh has started"))
        fixture.gate = gate
        fixture.response = "updated"
        let firstPull = Task { await fixture.store.refreshFromPull() }
        await fulfillment(of: [gate.started], timeout: 5)
        firstPull.cancel()
        let secondStarted = expectation(description: "Second pull joined the in-flight refresh")
        let secondPull = Task {
            secondStarted.fulfill()
            await fixture.store.refreshFromPull()
        }
        await fulfillment(of: [secondStarted], timeout: 5)
        gate.open()
        await firstPull.value
        await secondPull.value

        XCTAssertEqual(gate.requestCount, 4, "Leads, tasks, dashboard, and field options should each be requested once")
        XCTAssertEqual(fixture.store.leads.map(\.name), ["Updated lead"])
        XCTAssertNil(fixture.store.loadError)
        XCTAssertFalse(fixture.store.loading)
    }

    func testEndingSessionDuringPullCannotRestoreOldWorkspace() async {
        let fixture = RefreshFixture()
        await fixture.store.startLive(api: fixture.api)
        let gate = AuthorizationGate(started: expectation(description: "Refresh has started"))
        fixture.gate = gate
        fixture.response = "updated"
        let pull = Task { await fixture.store.refreshFromPull() }
        await fulfillment(of: [gate.started], timeout: 5)
        fixture.store.clear()
        gate.open()
        await pull.value

        XCTAssertTrue(fixture.store.leads.isEmpty)
        XCTAssertNil(fixture.store.api)
        XCTAssertNil(fixture.store.loadError)
        XCTAssertFalse(fixture.store.loading)
    }

    func testOfflineRefreshKeepsCachedWorkspaceAndRetryLoadsNewData() async {
        let fixture = RefreshFixture()
        await fixture.store.startLive(api: fixture.api)
        fixture.response = "offline"
        await fixture.store.refresh()
        XCTAssertEqual(fixture.store.loadError, URLError(.notConnectedToInternet).localizedDescription)
        XCTAssertFalse(fixture.store.loading)
        XCTAssertEqual(fixture.store.leads.map(\.name), ["Cached lead"])

        fixture.response = "updated"
        await fixture.store.refresh()
        XCTAssertNil(fixture.store.loadError)
        XCTAssertEqual(fixture.store.leads.map(\.name), ["Updated lead"])
    }
}

@MainActor
final class RefreshFixture {
    var response = "initial"
    var sessionValid = true
    private(set) var requests = 0
    let store = RepStore()
    var gate: AuthorizationGate?
    lazy var api: SalesDroneAPI = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [RefreshResponseProtocol.self]
        return SalesDroneAPI(baseURL: URL(string: "https://refresh.example/api/v1")!, configuration: configuration, validateSession: { [unowned self] in
            guard sessionValid else { throw APIError(status: 401, code: "SIGNED_OUT", message: "Signed out") }
        }) { [unowned self] _ in
            requests += 1
            await gate?.wait()
            return .init(idToken: response, appCheckToken: "fixture")
        }
    }()
}

@MainActor
final class AuthorizationGate {
    let started: XCTestExpectation
    private(set) var requestCount = 0
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    init(started: XCTestExpectation) { self.started = started }

    func wait() async {
        requestCount += 1
        if requestCount == 1 { started.fulfill() }
        guard !isOpen else { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    func open() {
        isOpen = true
        for waiter in waiters { waiter.resume() }
        waiters.removeAll()
    }
}

private final class RefreshResponseProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "refresh.example" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let url = request.url!
        let body: String
        switch url.lastPathComponent {
        case "leads":
            switch request.value(forHTTPHeaderField: "Authorization") {
            case "Bearer cancelled":
                client?.urlProtocol(self, didFailWithError: URLError(.cancelled))
                return
            case "Bearer offline":
                client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
                return
            case "Bearer malformed":
                body = "invalid"
            case "Bearer updated":
                body = #"{"items":[{"id":"lead","name":"Updated lead","stage":"New","version":2}]}"#
            default:
                body = #"{"items":[{"id":"lead","name":"Cached lead","stage":"New","version":1}]}"#
            }
        case "companies": body = #"{"items":[{"name":"Studio"}]}"#
        case "dashboard": body = dashboardFixtureJSON
        case "tasks": body = #"{"items":[]}"#
        case "field-options": body = #"{"values":{}}"#
        default:
            client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
            return
        }
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}
