import XCTest

extension XCUIApplication {
    func scrollTo(_ element: XCUIElement) {
        for _ in 0..<7 {
            if element.exists && element.isHittable && element.frame.midY < frame.maxY - 80 { return }
            swipeUp()
        }
    }

    func revealTab(_ title: String) -> XCUIElement {
        let tab = destinationTab(title)
        if tab.isHittable { return tab }
        let selected = tabBars.firstMatch.buttons.matching(NSPredicate(format: "isSelected == YES")).firstMatch
        if selected.isHittable { selected.tap() }
        if !tab.isHittable {
            let content = scrollViews.firstMatch
            if content.isHittable { content.swipeDown() } else { swipeDown() }
        }
        return tab
    }

    // iPhone Duo exposes the same native tab destinations as side toolbar buttons.
    func destinationTab(_ title: String) -> XCUIElement {
        let containers = descendants(matching: .any).matching(NSPredicate(
            format: "elementType IN %@",
            [XCUIElement.ElementType.tabBar.rawValue, XCUIElement.ElementType.toolbar.rawValue]
        ))
        return containers.buttons[title]
    }
}

@MainActor
final class SalesDroneUITests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() async throws {
        continueAfterFailure = false
        app.launchEnvironment["SALESDRONE_UI_TEST_SUITE"] = "SalesDrone.UITests." + UUID().uuidString
        app.launch()
        let demo = app.buttons["signin.demo"]
        if demo.waitForExistence(timeout: 2) { demo.tap() }
        XCTAssertTrue(app.staticTexts["Workspace overview"].waitForExistence(timeout: 8))
    }

    func testIconOnlyTabsKeepAccessibleNamesAndNavigate() {
        for title in ["Today", "Leads", "Tasks", "Workspace", "Search"] {
            let button = app.destinationTab(title)
            XCTAssertTrue(button.waitForExistence(timeout: 5), "Missing tab named " + title)
            XCTAssertEqual(button.label, title)
            button.tap()
            if title == "Search" {
                XCTAssertTrue(app.searchFields.firstMatch.waitForExistence(timeout: 5))
            } else {
                XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 5))
            }
        }
    }

    func testCallbackAndFollowUpSurviveRelaunch() throws {
        let title = "Proposal review " + UUID().uuidString.prefix(6)
        app.scrollTo(app.buttons["today.nextCall"])
        app.buttons["today.nextCall"].tap()
        app.buttons["lead.logCall"].tap()
        let followUp = app.switches["call.followUp"]
        XCTAssertTrue(followUp.waitForExistence(timeout: 5))
        let control = followUp.switches.firstMatch
        if control.exists { control.tap() } else { followUp.tap() }
        let next = app.textFields["call.nextAction"]
        XCTAssertTrue(next.waitForExistence(timeout: 3))
        next.tap()
        next.typeText(title + "\n")
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
        let save = app.buttons["rep.save"]
        if !save.wait(for: \.isHittable, toEqual: true, timeout: 2) {
            app.collectionViews.containing(.textField, identifier: "call.nextAction").firstMatch.swipeDown()
        }
        XCTAssertTrue(save.wait(for: \.isHittable, toEqual: true, timeout: 5))
        save.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 5), "The call form should close after saving")
        app.terminate()
        app.launch()
        let tasks = app.destinationTab("Tasks")
        XCTAssertTrue(tasks.waitForExistence(timeout: 8))
        tasks.tap()
        let saved = app.staticTexts[title]
        if !saved.isHittable { app.swipeUp() }
        XCTAssertTrue(saved.waitForExistence(timeout: 5))
    }

    func testNewEnquiryCanBeFoundInSearch() throws {
        app.destinationTab("Leads").tap()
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
        app.destinationTab("Search").tap()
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
        app.destinationTab("Workspace").tap()
        let team = app.buttons["Team"]
        app.scrollTo(team)
        XCTAssertTrue(team.waitForExistence(timeout: 5))
        team.tap()
        XCTAssertTrue(app.navigationBars["Team"].waitForExistence(timeout: 5))
        app.revealTab("Today").tap()
        app.buttons["Inbox"].tap()
        XCTAssertTrue(app.navigationBars["Inbox"].waitForExistence(timeout: 5))
    }

    func testAboutShowsBothVersionsAndWebsite() {
        app.buttons["Account settings"].tap()
        app.buttons["About SalesDrone"].tap()
        XCTAssertTrue(app.navigationBars["About SalesDrone"].waitForExistence(timeout: 5))
        for id in ["about.website", "about.iosVersion", "about.webVersion"] {
            XCTAssertTrue(app.descendants(matching: .any)[id].firstMatch.exists, id)
        }
    }

    func testLeadDirectorySeparatesCallingFromOpeningTheRecord() {
        app.destinationTab("Leads").tap()
        let row = app.cells.containing(.staticText, identifier: "Anika Rao").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        let call = row.buttons["leads.call"]
        XCTAssertTrue(call.isHittable)
        XCTAssertGreaterThanOrEqual(call.frame.height, 44)
        row.buttons["leads.open"].tap()

        let phone = app.descendants(matching: .any)["lead.phone"].firstMatch
        XCTAssertTrue(phone.waitForExistence(timeout: 5))
        XCTAssertTrue((phone.label + (phone.value as? String ?? "")).contains("+12025550100"))
        XCTAssertTrue(app.buttons["lead.call"].firstMatch.isHittable)
        XCTAssertTrue(app.buttons["lead.logCall"].exists)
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
