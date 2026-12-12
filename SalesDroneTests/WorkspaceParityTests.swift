import XCTest

@testable import SalesDrone

let dashboardFixtureJSON = """
    {"coverage":{"totalLeads":1300,"leadsTruncated":true,"callsTruncated":false,"tasksTruncated":false},
    "facts":{"overdueTasks":2,"dueToday":3,"pendingTasks":9,"calls14":12,"connected14":6,"knownScores":1,"highPriorityLeads":1},
    "trend":[{"date":"2026-12-10","calls":12,"connected":6,"newLeads":2}],"stages":[{"label":"New","value":10}],
    "outcomes":[],"workload":[],"scoreDistribution":[],"priority":[{"leadId":"p1","name":"Example","score":90}],
    "visualization":{"requested":"auto","field":"zone","label":"Zone","availableFields":[{"field":"zone","label":"Zone"}],
    "groups":[{"key":"v:north","label":"North","value":3,"empty":false,"filterable":true}]},"intelligenceEnabled":true}
    """

@MainActor final class WorkspaceParityTests: XCTestCase {
    func testDashboardTotalsUseAggregateAndDoNotCountOnlyLoadedLeads() throws {
        let dashboard = try JSONDecoder().decode(DashboardSnapshot.self, from: Data(dashboardFixtureJSON.utf8))
        XCTAssertEqual(dashboard.coverage.totalLeads, 1300)
        XCTAssertTrue(dashboard.coverage.leadsTruncated)
        XCTAssertEqual(dashboard.facts.connected14, 6)
        XCTAssertEqual(dashboard.trend.map(\.newLeads).reduce(0, +), 2)
        XCTAssertEqual(dashboard.priority.first?.leadId, "p1")
    }

    func testBatchPreviewIsReadOnlyAndRejectedStaleBatchIsAtomic() async throws {
        let suite = "salesdrone.parity." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = RepStore(defaults: defaults)
        store.startDemo()
        let initial = Array(store.leads.prefix(2))
        let input = CRMValue.object([
            "items": .list(initial.map { .object(["id": .text($0.id), "expectedVersion": .integer($0.version)]) }),
            "changes": .object(["stage": .text("Won")]),
        ])
        let review = try store.demoBatch(input, apply: false)
        XCTAssertEqual(review["changedCount"], .integer(2))
        XCTAssertEqual(Array(store.leads.prefix(2)), initial)
        var updated = initial[1]
        updated.company = "Revised"
        try await store.editLead(initial[1], to: updated)
        XCTAssertThrowsError(try store.demoBatch(input, apply: true))
        XCTAssertEqual(store.lead(initial[0].id), initial[0])
    }

    func testFieldLayoutAndHistoricalDates() throws {
        XCTAssertEqual(RepFields.ordered(["phone", "name", "email"], by: ["deleted", "email", "email"]), ["email", "phone", "name"])
        let now = Date()
        let task = RepTask(id: "task", createdAt: now, title: "Review proposal", dueAt: .distantFuture)
        let imported = RepActivity(id: "note", leadId: "lead", type: "note", notes: "Imported", createdAt: now, imported: true)
        XCTAssertEqual(LeadHistoryItem.task(task).recordedAt, now)
        XCTAssertNil(LeadHistoryItem.activity(imported).recordedAt)
    }

    func testCustomMultiselectAndColumnFiltersSurviveRoundTrip() throws {
        let raw =
            #"{"id":"l","name":"Ada","stage":"New","version":3,"company":"A Studio","customFields":{"cf_sector":["Print","Paper"]}}"#
        let lead = try JSONDecoder().decode(RepLead.self, from: Data(raw.utf8))
        let criteria = LeadCriteria(conditions: [
            .init(field: "company", op: "exact", value: "a studio"), .init(field: "cf_sector", op: "equals", value: "paper"),
        ])
        XCTAssertTrue(criteria.matches(lead))
        var edited = lead
        edited.customFields["cf_sector"] = .selections(["Paper", "Design"])
        let patch = RepLeadPatch(original: lead, edited: edited)
        let payload = try JSONDecoder().decode(CRMValue.self, from: JSONEncoder().encode(patch))
        XCTAssertEqual(payload["customFields"]["cf_sector"], .list([.text("Paper"), .text("Design")]))
        XCTAssertEqual(payload["expectedVersion"], .integer(3))
        XCTAssertNil(payload.fields["phone"])
    }

    func testWorkbookHeaderKeysAndIdentitySurviveRenamedHeaders() throws {
        let keys = ["cf_sector", "leadId", "leadVersion"]
        let records = [["Rebranded category", "SalesDrone lead ID", "SalesDrone version"], ["Paper", "l1", "8"]]
        let book = try ExcelWorkbook(data: ExcelWorkbook.write(records, fieldKeys: keys))
        let sheet = try XCTUnwrap(book.sheets.first)
        XCTAssertEqual(try book.fieldKeys(for: sheet), [0: "cf_sector", 1: "leadId", 2: "leadVersion"])
        let mapped = try CSVInput.map(book.read(sheet), header: 0, mapping: book.fieldKeys(for: sheet), date1904: false)
        XCTAssertEqual(mapped.first?["leadId"], "l1")
        XCTAssertEqual(mapped.first?["leadVersion"], "8")
    }

    func testNotificationDestinationsAcceptBothCurrentServerURLs() {
        XCTAssertEqual(SalesDronePush.route("/tasks?task=private-1"), .task("private-1"))
        XCTAssertEqual(SalesDronePush.route("/leads?lead=lead-1"), .lead("lead-1"))
        XCTAssertEqual(SalesDronePush.route("/leads/lead-1"), .lead("lead-1"))
        for unexpected in [
            "https://elsewhere.invalid/leads/x", "//elsewhere.invalid/leads/x", "/tasks?task=..", "/tasks?task=a%2Fb", "/leads/../b",
        ] {
            XCTAssertNil(SalesDronePush.route(unexpected))
        }
    }
}
