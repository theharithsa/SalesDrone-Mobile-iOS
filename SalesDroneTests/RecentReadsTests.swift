import XCTest
@testable import SalesDrone

@MainActor
final class RecentReadsTests: XCTestCase {
    func testRevisitingTabsAndRepeatingFiltersReusesReadsUntilPull() async throws {
        let fixture = RefreshFixture()
        let store = fixture.store
        await store.startLive(api: fixture.api)
        XCTAssertEqual(fixture.requests, 4)
        await store.revisitDashboard()
        await store.revisitDashboard()
        XCTAssertEqual(fixture.requests, 4)

        let first = try await store.search("Ada", stage: "New")
        fixture.response = "updated"
        let cached = try await store.search("Ada", stage: "New")
        XCTAssertEqual(first.items, cached.items)
        XCTAssertEqual(fixture.requests, 5)

        _ = try await store.search("Ada", cursor: "page+2", stage: "New")
        _ = try await store.search("Ada", stage: "Won")
        _ = try await store.search("Grace", stage: "New")
        _ = try await store.search("Ada", stage: "New", assignedTo: "rep")
        _ = try await store.search("Ada", stage: "New", assignedTo: "rep")
        XCTAssertEqual(fixture.requests, 9)
        await store.refreshFromPull()
        let refreshed = try await store.search("Ada", stage: "New")
        XCTAssertEqual(refreshed.items.first?.name, "Updated lead")
        XCTAssertEqual(fixture.requests, 14)
    }

    func testConcurrentWaitersShareOneRequestAndCancellationStaysLocal() async throws {
        let fixture = RefreshFixture()
        let gate = AuthorizationGate(started: expectation(description: "Search began"))
        await fixture.store.startLive(api: fixture.api)
        fixture.gate = gate
        let first = Task { try await fixture.store.search("Ada") }
        await fulfillment(of: [gate.started], timeout: 5)
        let joined = expectation(description: "Second reader started")
        let second = Task {
            joined.fulfill()
            return try await fixture.store.search("Ada")
        }
        await fulfillment(of: [joined], timeout: 5)
        first.cancel()
        gate.open()
        do {
            _ = try await first.value
            XCTFail("Cancelled reader returned a page")
        } catch is CancellationError {}
        let page = try await second.value
        XCTAssertEqual(page.items.first?.name, "Cached lead")
        XCTAssertEqual(gate.requestCount, 1)
    }

    func testCacheCannotSurviveClearOrPublishAnOldResponseIntoTheNextSession() async throws {
        let fixture = RefreshFixture()
        let gate = AuthorizationGate(started: expectation(description: "Read paused"))
        let store = fixture.store
        await store.startLive(api: fixture.api)
        _ = try await store.search("first")
        fixture.gate = gate
        let pending = Task { try await store.search("second") }
        await fulfillment(of: [gate.started], timeout: 5)
        store.clear()
        gate.open()
        do {
            _ = try await pending.value
            XCTFail("Old session supplied a page")
        } catch is CancellationError {}
        fixture.response = "updated"
        for term in ["first", "second"] {
            let page: RepPage<RepLead> = try await fixture.api.recent(.leads, query: [
                .init(name: "limit", value: "50"), .init(name: "search", value: term)
            ])
            XCTAssertEqual(page.items.first?.name, "Updated lead")
        }
        XCTAssertEqual(gate.requestCount, 3)
    }

    func testDeniedSessionCannotReuseCachedDirectoryAndMalformedResponsesAreRetried() async throws {
        let fixture = RefreshFixture()
        let store = fixture.store
        await store.startLive(api: fixture.api)
        _ = try await store.search("Ada")
        fixture.sessionValid = false
        do {
            _ = try await store.search("Ada")
            XCTFail("Expected session denial")
        } catch let error as APIError { XCTAssertEqual(error.status, 401) }
        fixture.sessionValid = true
        fixture.response = "malformed"
        do {
            _ = try await store.search("Ada")
            XCTFail("Expected decoding failure")
        } catch let error as APIError { XCTAssertEqual(error.code, "INVALID_RESPONSE") }
        fixture.response = "updated"
        let retried = try await store.search("Ada")
        XCTAssertEqual(retried.items.first?.name, "Updated lead")
    }

    func testBothCommittedAndUncertainWritesInvalidateCompaniesWhileOrdinaryGETStaysLive() async throws {
        let fixture = RefreshFixture()
        let api = fixture.api
        for _ in 0..<2 {
            let _: RepPage<CRMValue> = try await api.recent(.companies)
            let _: RepPage<CRMValue> = try await api.request("/companies")
        }
        XCTAssertEqual(fixture.requests, 3)
        let _: APIEmpty = try await api.request("/leads", method: "POST", body: ["name": "Sample"])
        let _: RepPage<CRMValue> = try await api.recent(.companies)
        XCTAssertEqual(fixture.requests, 5)
        fixture.response = "offline"
        do {
            let _: APIEmpty = try await api.request("/leads", method: "POST", body: ["name": "Sample"])
            XCTFail("Expected connection failure")
        } catch let error as URLError { XCTAssertEqual(error.code, .notConnectedToInternet) }
        let _: RepPage<CRMValue> = try await api.recent(.companies)
        XCTAssertEqual(fixture.requests, 7)
    }

    func testTwoSignedInClientsNeverShareTheSameSearch() async throws {
        let one = RefreshFixture()
        let two = RefreshFixture()
        two.response = "updated"
        await one.store.startLive(api: one.api)
        await two.store.startLive(api: two.api)
        let first = try await one.store.search("Ada")
        let second = try await two.store.search("Ada")
        XCTAssertEqual(first.items.first?.name, "Cached lead")
        XCTAssertEqual(second.items.first?.name, "Updated lead")
        XCTAssertEqual(one.requests, 5)
        XCTAssertEqual(two.requests, 5)
    }

    func testMonotonicExpiryEvictionAndOversizeBypassWithoutSleeping() async throws {
        var now = ContinuousClock.now
        let cache = RecentReads(now: { now })
        var requests = 0
        func page(_ name: String, bytes: Int = 1) async throws -> Int {
            try await cache.read(.leads, query: [.init(name: "search", value: name)]) {
                requests += 1
                return (requests, bytes)
            }
        }

        _ = try await page("a")
        now += .seconds(29)
        _ = try await page("a")
        XCTAssertEqual(requests, 1)
        now += .seconds(1)
        _ = try await page("a")
        XCTAssertEqual(requests, 2, "A hit must not extend the original expiry")
        for i in 1...24 { _ = try await page(String(i)) }
        _ = try await page("a")
        XCTAssertEqual(requests, 27)
        _ = try await page("large", bytes: 2 * 1024 * 1024)
        _ = try await page("a")
        XCTAssertEqual(requests, 29)
        for _ in 1...2 { _ = try await page("oversized", bytes: 3 * 1024 * 1024) }
        XCTAssertEqual(requests, 31)
    }

    func testTrendSortsCalendarDaysAndSkipsComparisonForIncompleteRanges() {
        let days = (1...14).map { day in
            DashboardSnapshot.Day(date: String(format: "2026-12-%02d", day), calls: day, connected: 1, newLeads: 0)
        }
        let calls = ActivityTrend(days: days.reversed(), metric: .calls)
        XCTAssertEqual(calls.previous, 28)
        XCTAssertEqual(calls.recent, 77)
        XCTAssertEqual(ActivityTrend(days: days, metric: .connected).recent, 7)
        XCTAssertEqual(ActivityTrend(days: days, metric: .leads).previous, 0)
        let incomplete = ActivityTrend(days: Array(days.prefix(5)), metric: .calls)
        XCTAssertNil(incomplete.previous)
        XCTAssertEqual(incomplete.recent, 15)
        XCTAssertNil(ActivityTrend(days: Array(days.dropFirst()) + [days.last!], metric: .calls).previous)
        XCTAssertTrue(ActivityTrend(days: [], metric: .calls).samples.isEmpty)
    }

    func testTrendRequiresRealCalendarDatesBeforeComparingWeeks() {
        func trend(first: String, remaining: [String]) -> ActivityTrend {
            let days = ([first] + remaining).map {
                DashboardSnapshot.Day(date: $0, calls: 1, connected: 0, newLeads: 0)
            }
            return ActivityTrend(days: days, metric: .calls)
        }

        let march = (2...14).map { String(format: "2026-03-%02d", $0) }
        for invalid in ["2026-02-29", "2026-03-01-extra", "2026-03-+1"] {
            let partial = trend(first: invalid, remaining: march)
            XCTAssertNil(partial.previous, invalid)
            XCTAssertEqual(partial.recent, 14, invalid)
        }
        let leapYear = (1...13).map { String(format: "2024-03-%02d", $0) }
        XCTAssertEqual(trend(first: "2024-02-29", remaining: leapYear).previous, 7)
    }
}
