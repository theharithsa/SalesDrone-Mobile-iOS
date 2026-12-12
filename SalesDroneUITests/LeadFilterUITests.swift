import XCTest

@MainActor
final class LeadFilterUITests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() async throws {
        continueAfterFailure = false
        app.launchEnvironment["SALESDRONE_UI_TEST_SUITE"] = "SalesDrone.UITests." + UUID().uuidString
        app.launch()
        app.buttons["signin.demo"].tap()
        app.destinationTab("Leads").tap()
        XCTAssertTrue(row("Anika Rao").waitForExistence(timeout: 6))
    }

    func testStageAndAssigneeShowOnlyMatchingLeads() {
        selectStage("Qualified")
        XCTAssertTrue(row("Anika Rao").waitForExistence(timeout: 5))
        XCTAssertTrue(row("Sam Arden").exists)
        XCTAssertTrue(row("Ravi Shah").waitForNonExistence(timeout: 5))

        filterMenu.tap()
        app.buttons["Assigned to me"].tap()
        XCTAssertTrue(row("Sam Arden").waitForNonExistence(timeout: 5))
        row("Anika Rao").tap()
        XCTAssertTrue(app.buttons["lead.logCall"].waitForExistence(timeout: 5))
        app.navigationBars["Lead"].buttons.firstMatch.tap()
        XCTAssertTrue(row("Anika Rao").waitForExistence(timeout: 5))
        XCTAssertFalse(row("Sam Arden").exists)
        XCTAssertFalse(row("Ravi Shah").exists)
    }

    func testNewMatchingEnquiryAppearsWhileStageFilterIsActive() {
        selectStage("New")
        XCTAssertTrue(row("Ishan Lal").waitForExistence(timeout: 5))
        XCTAssertTrue(row("Anika Rao").waitForNonExistence(timeout: 5))
        app.buttons["leads.new"].tap()
        let name = app.textFields["enquiry.name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Taylor Finch")
        let company = app.textFields["enquiry.company"]
        company.tap()
        company.typeText("Pine Studio")
        let phone = app.textFields["enquiry.phone"]
        phone.tap()
        phone.typeText("2025550147")
        app.buttons["rep.save"].tap()
        XCTAssertTrue(app.buttons["leads.new"].waitForExistence(timeout: 5))
        XCTAssertTrue(row("Taylor Finch").waitForExistence(timeout: 5))
        XCTAssertFalse(row("Anika Rao").exists)
    }

    func testCanRecoverFromAnEmptyFilter() {
        selectStage("Won")
        XCTAssertTrue(app.staticTexts["No matching leads"].waitForExistence(timeout: 5))
        XCTAssertFalse(row("Anika Rao").exists)
        let summary = app.descendants(matching: .any)["leads.filterSummary"].firstMatch
        XCTAssertTrue(summary.exists)
        XCTAssertTrue(summary.label.contains("Won"))
        filterMenu.tap()
        app.buttons["Clear filters"].tap()
        XCTAssertTrue(row("Anika Rao").waitForExistence(timeout: 5))
        XCTAssertTrue(row("Ravi Shah").exists)
        XCTAssertEqual(summary.label, "Recently updated")
    }

    private var filterMenu: XCUIElement {
        let identified = app.buttons["leads.filters"]
        return identified.exists ? identified : app.buttons["Filters"]
    }

    private func selectStage(_ stage: String) {
        filterMenu.tap()
        let choice = app.buttons[stage]
        if !choice.exists { app.buttons["Sales stage"].tap() }
        XCTAssertTrue(choice.waitForExistence(timeout: 5))
        choice.tap()
    }

    private func row(_ name: String) -> XCUIElement {
        app.buttons.matching(identifier: "leads.open")
            .matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch
    }
}
