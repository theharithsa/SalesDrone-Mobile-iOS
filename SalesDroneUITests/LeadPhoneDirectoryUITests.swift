import XCTest

@MainActor
final class LeadPhoneDirectoryUITests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() async throws {
        continueAfterFailure = false
        app.launchEnvironment["SALESDRONE_UI_TEST_SUITE"] = "SalesDrone.UITests." + UUID().uuidString
        let office: [String: Any] = ["id": "cf_office", "label": "Office", "type": "phone",
                                     "options": [], "required": false, "deleted": false]
        let fields: [String: Any] = ["values": [:], "customFields": [office]]
        var leads: [[String: Any]] = [
            ["id": "contact", "name": "Directory Contact", "stage": "New", "version": 1,
             "phone": "+1 202 555 0111", "customFields": ["cf_office": "+1 202 555 0122"]]
        ]
        for index in 1...40 {
            leads.append(["id": "row-\(index)", "name": "Directory Row \(index)", "stage": "New", "version": 1])
        }
        let data = try JSONSerialization.data(withJSONObject: ["fields": fields, "leads": leads])
        app.launchEnvironment["SALESDRONE_UI_TEST_LEADS"] = String(decoding: data, as: UTF8.self)
        app.launch()
        let demo = app.buttons["signin.demo"]
        XCTAssertTrue(demo.waitForExistence(timeout: 8))
        demo.tap()
        let tab = app.destinationTab("Leads")
        XCTAssertTrue(tab.waitForExistence(timeout: 8))
        tab.tap()
    }

    func testChooseOrCancelWhenTheLeadHasTwoPhoneNumbers() throws {
        let row = app.cells.containing(.staticText, identifier: "Directory Contact").firstMatch
        let call = row.buttons["leads.call"]
        XCTAssertTrue(call.waitForExistence(timeout: 5))
        call.tap()

        let main = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "+1 202 555 0111")).firstMatch
        let office = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "+1 202 555 0122")).firstMatch
        XCTAssertTrue(main.waitForExistence(timeout: 5))
        XCTAssertTrue(office.exists)
        XCTAssertTrue(office.label.contains("Office"))
        dismissNumberChoices(navigationTitle: "Leads")
        XCTAssertTrue(office.waitForNonExistence(timeout: 5))
        XCTAssertTrue(call.isHittable)

        #if targetEnvironment(simulator)
        call.tap()
        XCTAssertTrue(office.waitForExistence(timeout: 5))
        office.tap()
        // Simulators without a Phone handler return the native openURL failure to SalesDrone.
        let unavailable = app.staticTexts["The call was not started."]
        if unavailable.waitForExistence(timeout: 5) {
            app.buttons["OK"].tap()
        } else {
            let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
            let prompt = system.buttons.matching(NSPredicate(format: "label CONTAINS %@", "0122")).firstMatch
            XCTAssertTrue(prompt.waitForExistence(timeout: 5), "Expected the system's confirmation for the selected office line")
            system.buttons["Cancel"].tap()
        }
        XCTAssertTrue(call.wait(for: \.isHittable, toEqual: true, timeout: 5))
        #endif
    }

    func testBookModeLetsYouChooseANumberAndOpenTheLeadSeparately() {
        app.destinationTab("Today").tap()
        app.buttons["Account settings"].tap()
        app.buttons["settings.appearance"].tap()

        let bookMode = app.switches["Book mode"].firstMatch
        for _ in 0..<4 where !bookMode.isHittable { app.swipeUp() }
        XCTAssertTrue(bookMode.isHittable)
        let control = bookMode.switches.firstMatch
        if control.exists {
            control.tap()
        } else {
            bookMode.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        }
        XCTAssertTrue(NSPredicate(format: "value == '1'").evaluate(with: bookMode))
        app.buttons["appearance.save"].tap()
        let settings = app.navigationBars["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        settings.buttons.firstMatch.tap()
        app.destinationTab("Leads").tap()
        XCTAssertTrue(app.staticTexts["Lead index"].waitForExistence(timeout: 5))

        let call = app.buttons.matching(identifier: "leads.call")
            .matching(NSPredicate(format: "label == %@", "Call Directory Contact")).firstMatch
        XCTAssertTrue(call.isHittable)
        call.tap()
        let office = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "+1 202 555 0122")).firstMatch
        XCTAssertTrue(office.waitForExistence(timeout: 5))
        XCTAssertTrue(office.label.contains("Office"))
        let main = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "+1 202 555 0111")).firstMatch
        XCTAssertTrue(main.exists)
        dismissNumberChoices(navigationTitle: "Book mode")
        XCTAssertTrue(office.waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.buttons["lead.logCall"].exists)

        let open = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND identifier != %@",
                                                     "Directory Contact", "leads.call")).firstMatch
        XCTAssertTrue(open.isHittable)
        open.tap()
        XCTAssertTrue(app.buttons["lead.logCall"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["lead.phone"].firstMatch.exists)
    }

    private func dismissNumberChoices(navigationTitle: String) {
        let cancel = app.buttons["Cancel"]
        if cancel.exists {
            cancel.tap()
        } else {
            // The native popover dismisses when the user taps outside it.
            app.navigationBars[navigationTitle].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
    }

    func testNativeBottomTabsMinimizeAndRestoreOnReverseScroll() throws {
        guard #available(iOS 26, *) else { throw XCTSkip("Scroll minimization is available from iOS 26.") }
        let bar = app.tabBars.firstMatch
        guard bar.exists else { throw XCTSkip("This device presents a side toolbar.") }
        let today = bar.buttons["Today"]
        XCTAssertTrue(today.isHittable)
        let list = app.collectionViews.firstMatch
        list.swipeUp()
        XCTAssertTrue(today.wait(for: \.isHittable, toEqual: false, timeout: 4),
                      "The inactive tab should leave the hit-test area when the tab bar minimizes")
        list.swipeDown()
        XCTAssertTrue(today.wait(for: \.isHittable, toEqual: true, timeout: 4))
        today.tap()
        XCTAssertTrue(app.navigationBars["Today"].waitForExistence(timeout: 5))
    }
}
