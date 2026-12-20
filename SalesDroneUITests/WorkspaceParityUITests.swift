import XCTest

@MainActor final class WorkspaceParityUITests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() async throws {
        continueAfterFailure = false
        let member: [String: Any] = [
            "uid": "rep", "role": "Admin", "scope": "all", "active": true,
            "capabilities": ["leads:read", "leads:create", "leads:edit", "tasks:write", "members:write", "assignments:write", "imports:read", "imports:write"],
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
            "customFields": ["cf_product": "Basic"],
        ]
        let thread: [String: Any] = [
            "id": "mail-1", "subject": "Proposal review", "correspondent": "Synthetic contact", "unread": false, "canSend": true,
            "version": 1, "lead": ["id": "ada", "name": "Ada Field"],
        ]
        var detail = thread
        detail["messages"] = [["id": "m-1", "direction": "inbound", "body": "Please send the revised proposal.", "state": "Received"]]
        let product: [String: Any] = [
            "id": "cf_product", "type": "multiSelect", "label": "Product", "required": false, "deleted": false,
            "options": ["Basic", "Plus"],
        ]
        let fields: [String: Any] = [
            "version": 1, "values": ["stage": ["New", "Won"], "countryCode": ["+1"]], "customFields": [product],
            "fieldOrder": ["cf_product", "name", "company", "phone"],
        ]
        var renamed = fields
        renamed["version"] = 2
        renamed["choiceRename"] = ["status": "Pending", "updatedLeads": 40]
        let device = "DFC9B450-25E8-4391-99A3-B59B43004824"
        let routes: [String: Any] = [
            "GET /me": profile, "GET /dashboard": metrics, "GET /tasks": ["items": []], "GET /leads": ["items": [ada]],
            "GET /leads/ada": ada, "GET /leads/ada/activities": ["items": []], "GET /leads/ada/tasks": ["items": []],
            "GET /field-options": fields, "PATCH /field-options": ["fixtureUpdate": renamed],
            "GET /lead-scores": ["items": [["leadId": "ada", "score": 82, "status": "Ready", "sourceVersion": 2]]],
            "GET /devices": ["items": [["id": device, "label": "Test browser", "enabled": true]]],
            "POST /devices/" + device + "/test": ["ok": true],
            "GET /imports": ["items": [["id": "sample", "filename": "Example.csv", "status": "Preview", "total": 1, "imported": 0,
                                        "invalid": 1, "createdByUid": "rep", "version": 1]]],
            "GET /imports/sample/errors": ["items": [["index": 0, "error": "Review the phone number"]]],
            "GET /team": ["members": [["id": "rep", "name": "Test rep", "role": "Admin", "assigned": 12, "calls": 5,
                "connected": 3, "comments": 4, "completed": 2, "leadsWorked": 7, "stageChanges": 2, "pending": 2, "overdue": 1,
                "stages": [["label": "Won", "value": 3]]]], "unassigned": 0, "unlistedAssigned": 0],
            "GET /team/members/rep/activities": ["items": []],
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
        let quick = app.buttons["Quick navigation"].firstMatch
        if !quick.isHittable { app.swipeDown() }
        quick.tap()
        XCTAssertTrue(app.navigationBars["Quick navigation"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["People and permissions"].exists)
        XCTAssertFalse(app.buttons["Email Beta"].exists)
        XCTAssertFalse(app.buttons["Imports"].exists)
    }

    func testLeadScoreAndLegacyProductAreVisibleAndSecondProductCanBeAdded() {
        XCTAssertTrue(app.staticTexts["Workspace overview"].waitForExistence(timeout: 10))
        app.revealTab("Leads").tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Score 82/100'")).firstMatch
            .waitForExistence(timeout: 6))
        app.buttons["leads.open"].firstMatch.tap()
        XCTAssertTrue(app.buttons["lead.more"].waitForExistence(timeout: 5))
        app.buttons["lead.more"].tap()
        app.buttons["Edit lead"].tap()
        let product = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Product'")).firstMatch
        XCTAssertTrue(product.waitForExistence(timeout: 5))
        product.tap()
        let basic = app.switches["Basic"].firstMatch
        let plus = app.switches["Plus"].firstMatch
        XCTAssertTrue(basic.waitForExistence(timeout: 5))
        XCTAssertEqual(basic.value as? String, "1")
        plus.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        XCTAssertEqual(plus.value as? String, "1")
        XCTAssertEqual(basic.value as? String, "1")
        XCTAssertTrue(app.buttons["leadEditor.save"].isEnabled)
    }

    private func chooseQuickDestination(_ title: String) {
        XCTAssertTrue(app.staticTexts["Workspace overview"].waitForExistence(timeout: 10))
        app.revealTab("Workspace").tap()
        let quick = app.buttons["Quick navigation"].firstMatch
        XCTAssertTrue(quick.waitForExistence(timeout: 5))
        quick.tap()
        XCTAssertTrue(app.navigationBars["Quick navigation"].waitForExistence(timeout: 5))
        let destination = app.buttons[title].firstMatch
        app.scrollTo(destination)
        destination.tap()
    }

    func testQuickNavigationToTeamIncludesAssignmentAndOutreach() {
        chooseQuickDestination("Team activity")
        XCTAssertTrue(app.navigationBars["Team"].waitForExistence(timeout: 6))
        let member = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Test rep'")).firstMatch
        XCTAssertTrue(member.waitForExistence(timeout: 5))
        member.tap()
        XCTAssertTrue(app.staticTexts["Leads worked"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Connected"].exists)
        XCTAssertTrue(app.staticTexts["Stage changes"].exists)
    }

    func testRegisteredDeviceCanRequestDeliveryTestUsingIsolatedAPI() {
        XCTAssertTrue(app.staticTexts["Workspace overview"].waitForExistence(timeout: 10))
        app.buttons["Account settings"].tap()
        app.buttons["Push notifications"].tap()
        app.buttons["Registered devices"].tap()
        XCTAssertTrue(app.staticTexts["Test browser"].waitForExistence(timeout: 5))
        app.buttons["Send test"].tap()
        XCTAssertTrue(app.staticTexts["Test sent to the delivery service."].waitForExistence(timeout: 5))
    }

    func testImportHistoryOpensDetailedValidationReport() {
        chooseQuickDestination("Imports")
        XCTAssertTrue(app.buttons["Import history"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.buttons["Get CSV template"].exists)
        app.buttons["Import history"].tap()
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Example.csv'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        app.buttons["Validation errors"].tap()
        XCTAssertTrue(app.staticTexts["Review the phone number"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Export error report"].isEnabled)
    }

    func testAdminCanStartRenameAndSeePendingStatus() {
        chooseQuickDestination("Workspace settings")
        let fields = app.buttons["Fields and access"]
        XCTAssertTrue(fields.waitForExistence(timeout: 5))
        fields.tap()
        let rename = app.descendants(matching: .any)["Rename a saved choice"].firstMatch
        XCTAssertTrue(rename.waitForExistence(timeout: 5))
        rename.tap()
        app.descendants(matching: .any)["rename.field"].firstMatch.tap()
        app.buttons["Product"].firstMatch.tap()
        app.descendants(matching: .any)["rename.choice"].firstMatch.tap()
        app.buttons["Basic"].firstMatch.tap()
        let text = app.textFields["New choice name"]
        text.tap()
        text.typeText("Starter")
        app.buttons["Rename across leads"].tap()
        app.buttons["Confirm rename"].tap()
        XCTAssertTrue(app.buttons["Check progress"].waitForExistence(timeout: 6))
        XCTAssertFalse(rename.exists)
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
        let message = app.textViews["mail.message"]
        XCTAssertTrue(message.waitForExistence(timeout: 5))
        message.tap()
        message.typeText("Updated")
        app.buttons["Heading"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["Preview message"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Send email"].isEnabled)
        app.buttons["Cancel"].tap()
        app.buttons["Ada Field"].tap()
        XCTAssertTrue(app.navigationBars["Lead"].waitForExistence(timeout: 5))
    }
}
