import XCTest

@MainActor
final class SalesDroneUITests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() async throws {
        continueAfterFailure = false
        app.launchEnvironment["SALESDRONE_UI_TEST_SUITE"] = "SalesDrone.UITests." + UUID().uuidString
        app.launch()
        let demo = app.buttons["signin.demo"]
        if demo.waitForExistence(timeout: 2) { demo.tap() }
        XCTAssertTrue(app.buttons["today.nextCall"].waitForExistence(timeout: 8))
    }

    func testCallbackAndFollowUpSurviveRelaunch() throws {
        let title = "Proposal review " + UUID().uuidString.prefix(6)
        app.buttons["today.nextCall"].tap()
        app.buttons["lead.logCall"].tap()
        let followUp = app.switches["call.followUp"]
        XCTAssertTrue(followUp.waitForExistence(timeout: 5))
        let control = followUp.switches.firstMatch
        if control.exists { control.tap() } else { followUp.tap() }
        let next = app.textFields["call.nextAction"]
        XCTAssertTrue(next.waitForExistence(timeout: 3))
        next.tap()
        next.typeText(title)
        app.buttons["rep.save"].tap()
        XCTAssertTrue(app.buttons["lead.logCall"].waitForExistence(timeout: 5))
        app.terminate()
        app.launch()
        let tasks = app.tabBars.buttons["Tasks"]
        XCTAssertTrue(tasks.waitForExistence(timeout: 8))
        tasks.tap()
        let saved = app.staticTexts[title]
        if !saved.isHittable { app.swipeUp() }
        XCTAssertTrue(saved.waitForExistence(timeout: 5))
    }

    func testNewEnquiryCanBeFoundInSearch() throws {
        app.tabBars.buttons["Leads"].tap()
        app.buttons["leads.new"].tap()
        let name = app.textFields["enquiry.name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Lin Park")
        let company = app.textFields["enquiry.company"]
        company.tap()
        company.typeText("Copper Press")
        let phone = app.textFields["enquiry.phone"]
        phone.tap()
        phone.typeText("2025550173")
        app.buttons["rep.save"].tap()
        XCTAssertTrue(app.buttons["leads.new"].waitForExistence(timeout: 5))
        app.tabBars.buttons["Search"].tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("Copper")
        let row = app.buttons.containing(.staticText, identifier: "Lin Park").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        XCTAssertTrue(app.buttons["lead.logCall"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Copper Press"].exists)
    }

    func testWorkspaceModulesAndInboxOpen() throws {
        app.tabBars.buttons["Workspace"].tap()
        let team = app.buttons["Team"]
        XCTAssertTrue(team.waitForExistence(timeout: 5))
        team.tap()
        XCTAssertTrue(app.navigationBars["Team"].waitForExistence(timeout: 5))
        app.tabBars.buttons["Today"].tap()
        app.buttons["Inbox"].tap()
        XCTAssertTrue(app.navigationBars["Inbox"].waitForExistence(timeout: 5))
    }

    func testAppearanceAndDemoSessionPersist() throws {
        app.buttons["Account settings"].tap()
        app.buttons["settings.appearance"].tap()
        let dark = app.buttons["appearance.dark"]
        XCTAssertTrue(dark.waitForExistence(timeout: 5))
        dark.tap()
        app.buttons["appearance.save"].tap()
        XCTAssertTrue(app.buttons["settings.appearance"].waitForExistence(timeout: 5))
        app.terminate()
        app.launch()
        app.buttons["Account settings"].tap()
        app.buttons["settings.appearance"].tap()
        XCTAssertTrue(dark.waitForExistence(timeout: 5))
        XCTAssertTrue(dark.isSelected)
        app.buttons["appearance.system"].tap()
        app.buttons["appearance.save"].tap()
    }
}
