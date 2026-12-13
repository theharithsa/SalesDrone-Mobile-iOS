import XCTest

@MainActor final class WorkspaceParityUITests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() async throws {
        continueAfterFailure = false
        let member: [String: Any] = [
            "uid": "rep", "role": "Admin", "scope": "all", "active": true,
            "capabilities": ["leads:read", "leads:create", "leads:edit", "tasks:write", "members:write", "assignments:write"],
            "leadFeatureAccess": ["export": true, "intelligence": true],
        ]
        let profile: [String: Any] = [
            "identity": ["uid": "rep", "name": "Test rep", "email": "rep@example.invalid"], "mode": "live", "member": member,
            "preferences": [:], "emailBeta": true,
        ]
        let access: [String: Any] = [
            "requested": "auto", "field": "stage", "label": "Stage", "availableFields": [["label": "Stage", "field": "stage"]],
            "groups": [["key": "v:new", "label": "New", "value": 90]],
        ]
        let calls = [0, 1, 2, 0, 0, 1, 1, 0, 2, 0, 1, 1, 1, 2]
        let connected = [0, 0, 1, 0, 0, 0, 1, 0, 1, 0, 1, 0, 1, 1]
        let newLeads = [1, 0, 1, 2, 0, 0, 1, 0, 1, 1, 0, 0, 0, 1]
        let trend: [[String: Any]] = calls.indices.map { day in
            [
                "date": day < 2 ? "2026-11-\(29 + day)" : String(format: "2026-12-%02d", day - 1), "calls": calls[day],
                "connected": connected[day], "newLeads": newLeads[day],
            ]
        }
        let metrics: [String: Any] = [
            "coverage": ["totalLeads": 1300, "leadsTruncated": true, "callsTruncated": false, "tasksTruncated": false],
            "facts": [
                "overdueTasks": 3, "dueToday": 4, "pendingTasks": 7, "calls14": 12, "connected14": 6, "knownScores": 0,
                "highPriorityLeads": 0,
            ], "trend": trend, "visualization": access,
            "stages": [["label": "New", "value": 90]], "outcomes": [], "workload": [], "priority": [], "scoreDistribution": [],
            "intelligenceEnabled": true,
        ]
        let ada: [String: Any] = [
            "id": "ada", "name": "Ada Field", "company": "Field Studio", "stage": "New", "phone": "+12025550100", "version": 2,
        ]
        let thread: [String: Any] = [
            "id": "mail-1", "subject": "Proposal review", "correspondent": "Synthetic contact", "unread": false, "canSend": true,
            "version": 1, "lead": ["id": "ada", "name": "Ada Field"],
        ]
        var detail = thread
        detail["messages"] = [["id": "m-1", "direction": "inbound", "body": "Please send the revised proposal.", "state": "Received"]]
        let routes: [String: Any] = [
            "GET /me": profile, "GET /dashboard": metrics, "GET /tasks": ["items": []], "GET /leads": ["items": [ada]],
            "GET /leads/ada": ada, "GET /leads/ada/activities": ["items": []], "GET /leads/ada/tasks": ["items": []],
            "GET /field-options": ["values": ["stage": ["New", "Won"]], "customFields": []],
            "GET /companies": ["items": [["name": "Field Studio", "key": "field studio"]]],
            "GET /email/threads": ["items": [thread]], "GET /email/threads/mail-1": detail,
            "GET /email/preferences": ["version": 1, "leadUpdates": true, "dailyEnabled": true, "dailyTime": "09:00", "weeklyDay": 1],
            "PATCH /email/preferences": [
                "fixtureUpdate": ["version": 2, "leadUpdates": false, "dailyEnabled": true, "dailyTime": "09:00", "weeklyDay": 1]
            ], "GET /notifications": ["items": []],
        ]
        app.launchEnvironment["SALESDRONE_UI_TEST_SUITE"] = "SalesDrone.UITests." + UUID().uuidString
        app.launchEnvironment["SALESDRONE_UI_TEST_API"] = String(
            decoding: try JSONSerialization.data(withJSONObject: routes), as: UTF8.self)
        app.launch()
    }

    func testRestoredWorkspaceOpensWithServerMetricsAndCompanyDrilldown() {
        XCTAssertTrue(app.staticTexts["Workspace overview"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["signin.demo"].isHittable)
        let count = app.descendants(matching: .any)["dashboard.metric.Active leads"].firstMatch
        XCTAssertTrue(count.isHittable)
        XCTAssertEqual((count.value as? String)?.filter(\.isNumber), "1300")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Metrics first on Today"
        shot.lifetime = .keepAlways
        add(shot)
        app.revealTab("Leads").tap()
        let companies = app.buttons["Companies"].firstMatch
        app.scrollTo(companies)
        companies.tap()
        app.buttons["Field Studio"].firstMatch.tap()
        let lead = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Ada Field")).firstMatch
        XCTAssertTrue(lead.waitForExistence(timeout: 5))
        lead.tap()
        XCTAssertTrue(app.navigationBars["Lead"].waitForExistence(timeout: 5))
    }

    func testTodayMetricsAndWorkspaceComparisonsHaveDistinctContent() {
        let overview = app.staticTexts["Workspace overview"]
        XCTAssertTrue(overview.waitForExistence(timeout: 10))
        let activity = app.staticTexts["Activity"]
        XCTAssertFalse(activity.exists)
        for label in ["Active leads", "New leads", "Calls logged", "Connected", "Open tasks", "Overdue"] {
            XCTAssertTrue(app.descendants(matching: .any)["dashboard.metric." + label].firstMatch.exists, label)
        }

        app.revealTab("Workspace").tap()
        XCTAssertTrue(activity.waitForExistence(timeout: 5))
        XCTAssertFalse(overview.exists)
        XCTAssertFalse(app.descendants(matching: .any)["dashboard.metric.Active leads"].firstMatch.exists)
        let previous = app.descendants(matching: .any)["workspace.total.previous"].firstMatch
        let recent = app.descendants(matching: .any)["workspace.total.recent"].firstMatch
        XCTAssertEqual(previous.value as? String, "5")
        XCTAssertEqual(recent.value as? String, "7")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Workspace activity"
        shot.lifetime = .keepAlways
        add(shot)
        app.segmentedControls.buttons["Connected"].tap()
        XCTAssertEqual(previous.value as? String, "2")
        XCTAssertEqual(recent.value as? String, "4")
        app.segmentedControls.buttons["New leads"].tap()
        XCTAssertEqual(previous.value as? String, "5")
        XCTAssertEqual(recent.value as? String, "3")

        let insights = app.buttons["Workspace insights"]
        app.scrollTo(insights)
        insights.tap()
        XCTAssertTrue(app.staticTexts["Lead breakdown"].waitForExistence(timeout: 5))
        XCTAssertFalse(activity.exists)
        XCTAssertFalse(overview.exists)
        app.revealTab("Today").tap()
        XCTAssertTrue(overview.waitForExistence(timeout: 5))
        app.buttons["dashboard.details"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Lead breakdown"].waitForExistence(timeout: 5))
    }

    func testMemberCanSaveEmailPreferences() {
        XCTAssertTrue(app.staticTexts["Workspace overview"].waitForExistence(timeout: 10))
        app.buttons["Account settings"].tap()
        app.buttons["Email preferences"].tap()
        let updates = app.switches.matching(NSPredicate(format: "label CONTAINS[c] %@", "lead updates")).firstMatch
        XCTAssertTrue(updates.waitForExistence(timeout: 5))
        XCTAssertEqual(updates.value as? String, "1")
        updates.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        XCTAssertEqual(updates.value as? String, "0")
        let save = app.buttons["Save changes"]
        app.scrollTo(save)
        XCTAssertTrue(save.isEnabled)
        save.tap()
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        XCTAssertEqual(
            XCTWaiter.wait(
                for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == false"), object: save)], timeout: 5),
            .completed)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons["Email preferences"].tap()
        XCTAssertTrue(updates.waitForExistence(timeout: 5))
        XCTAssertEqual(updates.value as? String, "0")
    }

    func testReadOnlyMemberSeesLeadsWithoutBatchOrAdministration() throws {
        var routes = try XCTUnwrap(
            try JSONSerialization.jsonObject(with: Data(try XCTUnwrap(app.launchEnvironment["SALESDRONE_UI_TEST_API"]).utf8))
                as? [String: Any])
        var profile = try XCTUnwrap(routes["GET /me"] as? [String: Any])
        profile["member"] = ["uid": "rep", "role": "Viewer", "scope": "assigned", "active": true, "capabilities": ["leads:read"]]
        profile["emailBeta"] = false
        routes["GET /me"] = profile
        app.launchEnvironment["SALESDRONE_UI_TEST_API"] = String(
            decoding: try JSONSerialization.data(withJSONObject: routes), as: UTF8.self)
        app.launch()
        XCTAssertTrue(app.staticTexts["Workspace overview"].waitForExistence(timeout: 10))
        app.revealTab("Leads").tap()
        app.scrollTo(app.buttons["Companies"])
        XCTAssertTrue(app.buttons["Companies"].exists)
        XCTAssertFalse(app.buttons["Batch edit leads"].exists)
        app.revealTab("Workspace").tap()
        let preferences = app.buttons["Email preferences"]
        app.scrollTo(preferences)
        XCTAssertTrue(preferences.exists)
        XCTAssertFalse(app.buttons["Email Beta"].exists)
        XCTAssertFalse(app.buttons["Workspace settings"].exists)
    }

    func testPilotMemberOpensEmailAndRepliesInNativeComposer() {
        XCTAssertTrue(app.staticTexts["Workspace overview"].waitForExistence(timeout: 10))
        app.revealTab("Workspace").tap()
        let email = app.buttons["Email Beta"].firstMatch
        app.scrollTo(email)
        email.tap()
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Proposal review")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        XCTAssertTrue(app.staticTexts["Please send the revised proposal."].waitForExistence(timeout: 5))
        app.buttons["Reply"].tap()
        XCTAssertTrue(app.navigationBars["Reply"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Send email"].isEnabled)
        app.buttons["Cancel"].tap()
        app.buttons["Ada Field"].tap()
        XCTAssertTrue(app.navigationBars["Lead"].waitForExistence(timeout: 5))
    }
}
