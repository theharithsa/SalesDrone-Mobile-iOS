import SwiftUI
import XCTest

@testable import SalesDrone

@MainActor final class Web217ParityTests: XCTestCase {
    private let config: CRMValue = .object([
        "version": .integer(6), "values": .object(["stage": .list([.text("Open")])]),
        "customFields": .list([
            .object([
                "id": .text("cf_product"), "label": .text("Product"), "type": .text("multiSelect"),
                "options": .list([.text("Basic"), .text("Plus")]),
            ]),
            .object([
                "id": .text("cf_inactive"), "type": .text("select"), "deleted": .bool(true), "options": .list([.text("West")]),
            ]),
        ]),
    ])

    func testOlderProductSurvivesEditsAndMatchesEachExactChoice() throws {
        let saved = RepLead(id: "one", name: "Example", version: 9, customFields: ["cf_product": .text("Retired")])
        var edited = saved
        let options = try XCTUnwrap(saved.customFields["cf_product"]).settingChoice("Plus", selected: true)
        XCTAssertEqual(options, .selections(["Retired", "Plus"]))
        edited.customFields["cf_product"] = options
        let patch = RepLeadPatch(original: saved, edited: edited)
        let json = try JSONDecoder().decode(CRMValue.self, from: JSONEncoder().encode(patch))
        XCTAssertEqual(json["expectedVersion"], .integer(9))
        XCTAssertEqual(json["customFields"]["cf_product"], .list([.text("Retired"), .text("Plus")]))
        for option in ["Retired", "Plus"] {
            let condition = LeadCondition(field: "cf_product", op: "exact", value: option)
            XCTAssertTrue(LeadCriteria(conditions: [condition]).matches(edited))
        }
        XCTAssertEqual(options.settingChoice("Retired", selected: false), .selections(["Plus"]))
        XCTAssertTrue(LeadCriteria(term: "plus").matches(edited))
        let full = RepFieldValue.selections((1...30).map(String.init))
        XCTAssertEqual(full.settingChoice("one more", selected: true), full)
    }

    func testLeadEditOnlySendsChangedContactFieldsAndNewComment() throws {
        let original = RepLead(id: "one", name: "Example", countryCode: "+91", comments: "Previous")
        var edited = original
        edited.countryCode = "+1"
        edited.legacyStatus = "Discussed"
        let patch = RepLeadPatch(original: original, edited: edited, comment: "  New note  ")
        let json = try JSONDecoder().decode(CRMValue.self, from: JSONEncoder().encode(patch))
        XCTAssertEqual(
            json,
            .object([
                "expectedVersion": .integer(1), "countryCode": .text("+1"),
                "legacyStatus": .text("Discussed"), "comments": .text("New note"),
            ]))
        XCTAssertEqual(patch.applying(to: original).comments, "Previous")
        XCTAssertNil(RepLeadPatch(original: original, edited: original).comments)
    }

    func testRenameSendsVersionAndRequiredValuesButNoUnrelatedEdits() throws {
        let rename = FieldChoiceRename(fieldID: "cf_product", from: "Basic", to: "  Starter ")
        let request = try XCTUnwrap(rename.payload(for: config))
        XCTAssertEqual(
            request,
            .object([
                "expectedVersion": .integer(6), "values": config["values"],
                "renameChoice": .object(["fieldId": .text("cf_product"), "from": .text("Basic"), "to": .text("Starter")]),
            ]))
        XCTAssertEqual(FieldChoiceRename.eligible(in: config).count, 1)
        for name in ["", "Basic", "ＰＬＵＳ", "plUs", String(repeating: "🙂", count: 51)] {
            XCTAssertNil(FieldChoiceRename(fieldID: "cf_product", from: "Basic", to: name).payload(for: config))
        }
        var pending = config.fields
        pending["choiceRename"] = .object(["status": .text("Pending")])
        XCTAssertNil(rename.payload(for: .object(pending)))
    }

    func testImportMappingsReuseExistingChoicesPreserveNoteOrderAndLeadingZeros() throws {
        let template = try CSVInput.table(ImportColumnSetup.template)
        XCTAssertEqual(CSVInput.defaultMapping(template[0]).count, template[0].count)
        var setup = ImportColumnSetup(comments: [2, 1], newFields: [3: "product", 4: "Asset code"])
        let columns = ["Phone", "Call", "Follow-up", "Product", "Asset code"]
        let row = ["5551234", "Hello", "Try again", "Plus", "00053"]
        let plan = try setup.resolve(config, mapping: [0: "phone"], status: "none")
        let patch = try XCTUnwrap(plan.patch)
        XCTAssertEqual(plan.mapping[3], "cf_product")
        XCTAssertEqual(patch["customFields"].entries.count, 3)
        XCTAssertEqual(patch["expectedVersion"], .integer(6))
        let mapped = try CSVInput.map([columns, row], header: 0, mapping: plan.mapping, date1904: false)
        let key = try XCTUnwrap(plan.mapping[4])
        XCTAssertEqual(mapped[0][key], "00053")
        XCTAssertEqual(setup.notes(for: row, headers: columns).map(\.notes), ["Hello", "Try again"])
        XCTAssertEqual(setup.notes(for: row, headers: columns).map(\.sourceIndex), [1, 2])
        setup.newFields[4] = "Product"
        XCTAssertThrowsError(try setup.resolve(config, mapping: [:], status: "none"))
        setup.newFields = [3: "Product"]
        XCTAssertThrowsError(try setup.resolve(config, mapping: [:], status: "cf_product"))
        XCTAssertNil(try setup.resolve(config, mapping: [:], status: "none").patch)
    }

    func testImportErrorsSkipEmptyChunksAndRejectRepeatingCursor() async throws {
        let record =
            #"{"id":"j","filename":"input.csv","createdByUid":"one","status":"Preview","total":12,"imported":0,"invalid":1}"#
        let job = try JSONDecoder().decode(ImportJobRecord.self, from: Data(record.utf8))
        XCTAssertTrue(job.canReadErrors(uid: "one", scope: "assigned"))
        XCTAssertTrue(job.canReadErrors(uid: "two", scope: "all"))
        XCTAssertFalse(job.canReadErrors(uid: "two", scope: "assigned"))
        let result = try await ImportValidationError.all { cursor in
            cursor == nil
                ? .init(items: [], nextCursor: "second") : .init(items: [.init(index: 8, error: "Invalid date")], nextCursor: nil)
        }
        XCTAssertEqual(result.map(\.index), [8])
        do {
            _ = try await ImportValidationError.all { _ in .init(items: [], nextCursor: "repeat") }
            XCTFail("A repeated cursor should stop the export")
        } catch RepIssue.badPage {}
    }

    func testScoresAreBatchedAndNeverExposeStaleNumbers() {
        let request = DirectoryScore.Request(uid: "rep", leads: (1...206).map { .init(id: String($0), version: 1) })
        XCTAssertEqual(request.batches.map(\.count), [100, 100, 6])
        let score = DirectoryScore(
            leadId: "1", status: "Ready", score: 79, sourceVersion: 1, knownFactors: 2,
            totalFactors: 3, hasRisk: true, band: "High")
        XCTAssertEqual(score.summary(version: 1), "Score 79/100 · High · 2/3 factors · Reported risk")
        XCTAssertEqual(score.summary(version: 2), "Unscored")
    }

    func testNativeEmailRoundTripAndPlainTextFallback() throws {
        let draft = EmailDraft()
        draft.editor.text = "One <two> & three"
        draft.textViewDidChange(draft.editor)
        XCTAssertNil(draft.html)
        draft.editor.selectedRange = NSRange(location: 0, length: 3)
        draft.apply(.bold)
        draft.apply(.italic)
        draft.apply(.underline)
        _ = draft.editLink()
        draft.setLink(URL(string: "https://example.invalid/one?x=1&y=2"))
        let html = try XCTUnwrap(draft.html)
        XCTAssertTrue(html.contains("<strong>"))
        XCTAssertTrue(html.contains("<em>"))
        XCTAssertTrue(html.contains("<u>"))
        XCTAssertTrue(html.contains("x=1&amp;y=2"))
        XCTAssertTrue(html.contains("&lt;two&gt; &amp;"))
        let native = try XCTUnwrap(FormattedMessage.render(html))
        XCTAssertEqual(String(native.characters), draft.body)
        let reply = draft.payload(lead: "", subject: "", reply: .object(["version": .integer(7)]))
        XCTAssertEqual(reply["expectedVersion"], .integer(7))
        XCTAssertEqual(reply["html"], .text(html))
        XCTAssertNil(reply.fields["leadId"])
        XCTAssertNil(MailFormat.link("file:///tmp/test"))
        XCTAssertNil(MailFormat.link("javascript:alert(1)"))
        XCTAssertNil(FormattedMessage.render("<!DOCTYPE x><p>Unsafe</p>"))
        XCTAssertNil(FormattedMessage.render("<p>Unclosed"))
        XCTAssertEqual(FormattedMessage.splitReply("Update\nOn Monday wrote:\n> old").1, "On Monday wrote:\n> old")
    }

    func testEmailParagraphToolsAndSizeLimits() throws {
        for (format, tag) in [(MailFormat.bullet, "ul"), (.number, "ol"), (.heading, "h2"), (.quote, "blockquote")] {
            let draft = EmailDraft()
            draft.editor.text = "First\nSecond"
            draft.editor.selectedRange = NSRange(location: 0, length: draft.editor.textStorage.length)
            draft.apply(format)
            let html = try XCTUnwrap(draft.html)
            XCTAssertTrue(html.hasPrefix("<\(tag)>"))
            XCTAssertNotNil(FormattedMessage.render(html))
            if format == .number { XCTAssertEqual(html, "<ol><li>First</li><li>Second</li></ol>") }
        }
        let draft = EmailDraft()
        draft.editor.text = String(repeating: "🙂", count: 8001)
        draft.textViewDidChange(draft.editor)
        XCTAssertFalse(draft.canSend)
    }

    func testAppearanceAndSectionPreferencesRespectSystemAndValidateSavedValues() throws {
        let values = try JSONDecoder().decode(
            LiveProfile.Preferences.self, from: Data(#"{"fontStyle":"lora","displayScale":110}"#.utf8))
        let prefs = AccountPreferences(values)
        XCTAssertEqual(prefs.fontStyle, .lora)
        XCTAssertEqual(prefs.displayScale, 110)
        XCTAssertEqual(ReadingPreferences.adjusted(.large, scale: 110), .xLarge)
        XCTAssertEqual(ReadingPreferences.adjusted(.accessibility3, scale: 85), .accessibility3)
        XCTAssertEqual(LeadSection.order(["Conversation", "Conversation", "Lead journey"]), LeadSection.allCases)
        XCTAssertEqual(LeadSection.order(LeadSection.allCases.reversed().map(\.rawValue)).first, .journey)
    }

    func testAdditionalRoutesUseBoundedTelemetryNames() {
        for (method, path, name) in [
            ("GET", "/summary", "activity.summary"), ("GET", "/lead-assistant/index", "research.index.status"),
            ("GET", "/lead-scores", "lead.scores.list"), ("GET", "/imports/one/errors", "import.errors.list"),
            ("GET", "/devices", "device.list"), ("POST", "/devices/one/test", "device.test"),
        ] {
            XCTAssertEqual(MobileAPITelemetry.operation(method: method, path: path), name)
            let url = MobileAPITelemetry.redactedURL("https://example.firebaseapp.com/api/v1\(path)?ids=private")
            XCTAssertFalse(url.contains("private"))
            XCTAssertFalse(url.contains("/one/"))
        }
    }
}
