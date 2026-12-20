import XCTest

@MainActor
final class LeadEditingUITests: XCTestCase {
    func testEditArchiveAndRestoreLead() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["SALESDRONE_UI_TEST_SUITE"] = "SalesDrone.UITests." + UUID().uuidString
        app.launch()
        let demo = app.buttons["signin.demo"]
        if demo.waitForExistence(timeout: 2) { demo.tap() }
        let nextCall = app.buttons["today.nextCall"]
        app.scrollTo(nextCall)
        XCTAssertTrue(nextCall.waitForExistence(timeout: 8))
        nextCall.tap()

        let more = app.buttons["lead.more"]
        XCTAssertTrue(more.waitForExistence(timeout: 5))
        more.tap()
        app.buttons["Edit lead"].tap()
        let field = app.textFields["leadEditor.company"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("West")
        let expectedCompany = (field.value as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        XCTAssertTrue(expectedCompany.contains("West"))
        XCTAssertEqual(expectedCompany.replacingOccurrences(of: "West", with: ""), "Northline Studio")
        app.buttons["leadEditor.save"].tap()
        XCTAssertTrue(app.staticTexts[expectedCompany].waitForExistence(timeout: 5))

        more.tap()
        app.buttons["Archive lead"].tap()
        let confirm = app.buttons["Archive lead"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()

        let workspace = app.revealTab("Workspace")
        XCTAssertTrue(workspace.waitForExistence(timeout: 5))
        workspace.tap()
        let archives = app.buttons["Archives"]
        app.scrollTo(archives)
        archives.tap()
        let actions = app.buttons["Actions for Anika Rao"]
        XCTAssertTrue(actions.waitForExistence(timeout: 5))
        actions.tap()
        app.buttons["Restore lead"].tap()
        app.buttons["Restore Anika Rao"].tap()
        XCTAssertTrue(actions.waitForNonExistence(timeout: 5))

        app.revealTab("Search").tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText(expectedCompany)
        let lead = app.buttons.containing(.staticText, identifier: "Anika Rao").firstMatch
        XCTAssertTrue(lead.waitForExistence(timeout: 5))
        lead.tap()
        XCTAssertTrue(app.staticTexts[expectedCompany].waitForExistence(timeout: 5))
    }
}
